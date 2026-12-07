import { ConvexError, v } from 'convex/values'

import { callLifetime, retainFragments, sessionPattern, tokenPattern } from '../lib/companion/protocol'
import { retainSources } from '../lib/companion/sources'
import { internal } from './_generated/api'
import type { Id } from './_generated/dataModel'
import { internalMutation, mutation, query, type QueryCtx } from './_generated/server'
import { presence } from './companionAccess'
import { connection, fragment, presentation, source } from './companionTypes'
import { callForDevice, deviceById, pairForDevice } from './get'

function authenticate(secret: string) {
    const expected = process.env.RETENIO_COMPANION_SECRET
    if (!expected || !tokenPattern.test(expected) || secret !== expected) {
        throw new ConvexError('Unauthorized.')
    }
}

export const markCall = mutation({
    args: { secret: v.string(), deviceToken: v.string(), sessionId: v.string(), issuedAt: v.number(), ended: v.boolean() },
    handler: async (ctx, { secret, deviceToken, sessionId, issuedAt, ended }) => {
        authenticate(secret)
        if (!sessionPattern.test(sessionId) || issuedAt + callLifetime <= Date.now()) {
            return
        }
        const device = await deviceById(ctx, deviceToken)
        if (!device) {
            return
        }
        const previous = await callForDevice(ctx, device._id)
        if (previous && (previous.sessionId === sessionId ? previous.ended || !ended : previous.issuedAt >= issuedAt)) {
            return
        }
        const call = { deviceId: device._id, sessionId, issuedAt, ended }
        if (previous) {
            await ctx.db.patch('companionCalls', previous._id, { ...call, feed: undefined })
        } else {
            await ctx.db.insert('companionCalls', call)
        }
        if (previous?.sessionId !== sessionId) {
            await ctx.scheduler.runAt(issuedAt + callLifetime, internal.companion.expireCall, { deviceId: device._id, sessionId })
        }
    }
})

export const expireCall = internalMutation({
    args: { deviceId: v.id('devices'), sessionId: v.string() },
    handler: async (ctx, { deviceId, sessionId }) => {
        const call = await callForDevice(ctx, deviceId)
        if (call?.sessionId === sessionId) {
            await ctx.db.delete('companionCalls', call._id)
        }
    }
})

export const sidebandCalls = query({
    args: { secret: v.string() },
    handler: async (ctx, { secret }) => {
        authenticate(secret)
        const calls = await ctx.db
            .query('companionCalls')
            .withIndex('by_ended', (q) => q.eq('ended', false))
            .collect()
        const active = await Promise.all(
            calls.map(async ({ deviceId, sessionId }) => {
                const pair = await pairForDevice(ctx, deviceId)
                if (!pair) {
                    return null
                }
                const viewers = await presence.listRoom(ctx, pair._id, true, 1)
                return viewers.length ? { deviceId, pairId: pair._id, sessionId } : null
            })
        )
        return active.filter((call) => call !== null)
    }
})

const sidebandArgs = { secret: v.string(), deviceId: v.id('devices'), pairId: v.id('pairs'), sessionId: v.string() }

async function activeCall(ctx: QueryCtx, deviceId: Id<'devices'>, pairId: Id<'pairs'>, sessionId: string) {
    const [call, pair] = await Promise.all([callForDevice(ctx, deviceId), ctx.db.get('pairs', pairId)])
    return call && !call.ended && call.sessionId === sessionId && pair?.deviceId === deviceId ? call : null
}

export const updateSideband = mutation({
    args: {
        ...sidebandArgs,
        status: v.optional(connection),
        fragments: v.optional(v.array(fragment)),
        sources: v.optional(v.array(source)),
        presentation: v.optional(presentation),
        ended: v.optional(v.boolean())
    },
    handler: async (ctx, { secret, deviceId, pairId, sessionId, status, fragments, sources, presentation, ended }) => {
        authenticate(secret)
        const call = await activeCall(ctx, deviceId, pairId, sessionId)
        if (!call) {
            return
        }
        if (ended) {
            await ctx.db.patch('companionCalls', call._id, { ended: true, feed: undefined })
            return
        }
        const current = call.feed?.pairId === pairId ? call.feed : undefined
        const feed = {
            pairId,
            status: status ?? current?.status ?? ('connecting' as const),
            fragments: fragments ? retainFragments(current?.fragments ?? [], fragments.slice(0, 64)) : (current?.fragments ?? []),
            sources: sources?.length ? retainSources(current?.sources ?? [], sources.slice(0, 8)) : current?.sources,
            presentation: presentation && presentation.through >= (current?.presentation?.through ?? -1) ? presentation : current?.presentation
        }
        await ctx.db.patch('companionCalls', call._id, { feed })
    }
})

export const sidebandSnapshot = query({
    args: sidebandArgs,
    handler: async (ctx, { secret, deviceId, pairId, sessionId }) => {
        authenticate(secret)
        const call = await activeCall(ctx, deviceId, pairId, sessionId)
        if (!call) {
            return null
        }
        const feed = call.feed?.pairId === pairId ? call.feed : undefined
        return { presentation: feed?.presentation, fragments: feed?.fragments ?? [] }
    }
})
