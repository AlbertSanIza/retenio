import { ConvexError, v } from 'convex/values'

import { callLifetime } from '../lib/companion/protocol'
import { internal } from './_generated/api'
import { internalMutation, mutation, query } from './_generated/server'
import { callForDevice, deviceById, pairForScreen } from './get'

function authenticate(secret: string) {
    const expected = process.env.RETENIO_COMPANION_SECRET
    if (!expected || secret !== expected) {
        throw new ConvexError('Unauthorized.')
    }
}

export const markCall = mutation({
    args: { secret: v.string(), deviceToken: v.string(), sessionId: v.string(), issuedAt: v.number(), ended: v.boolean() },
    handler: async (ctx, { secret, deviceToken, sessionId, issuedAt, ended }) => {
        authenticate(secret)
        if (issuedAt + callLifetime <= Date.now()) {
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
            await ctx.db.patch('companionCalls', previous._id, call)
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

export const streamCall = query({
    args: { secret: v.string(), screenId: v.string() },
    handler: async (ctx, { secret, screenId }) => {
        authenticate(secret)
        const pair = await pairForScreen(ctx, screenId)
        const call = pair && (await callForDevice(ctx, pair.deviceId))
        return call && !call.ended ? { sessionId: call.sessionId, startedAt: call.issuedAt } : null
    }
})
