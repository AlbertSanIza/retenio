import { ConvexError, v } from 'convex/values'
import { callLifetime, captionTurns, pairingLifetime, retainFragments, sessionPattern, tokenPattern } from '../lib/companion/protocol'
import { retainSources } from '../lib/companion/sources'
import { internal } from './_generated/api'
import type { Doc, Id } from './_generated/dataModel'
import { internalMutation, mutation, query, type MutationCtx, type QueryCtx } from './_generated/server'
import { findScreen, presence, tokenHash } from './companionAccess'
import { connection, fragment, presentation, source, theme } from './companionTypes'

function authenticate(secret: string) {
    const expected = process.env.RETENIO_COMPANION_SECRET
    if (!expected || !tokenPattern.test(expected) || secret !== expected) throw new ConvexError('Unauthorized.')
}

async function findDevice(ctx: QueryCtx, deviceToken: string) {
    const keyHash = await tokenHash(deviceToken)
    return ctx.db
        .query('companionDevices')
        .withIndex('by_key', (q) => q.eq('keyHash', keyHash))
        .unique()
}

function findCaptions(ctx: QueryCtx, deviceId: Id<'companionDevices'>) {
    return ctx.db
        .query('companionCaptions')
        .withIndex('by_device', (q) => q.eq('deviceId', deviceId))
        .unique()
}

async function clearCaptions(ctx: MutationCtx, deviceId: Id<'companionDevices'>) {
    const captions = await findCaptions(ctx, deviceId)
    if (captions) await ctx.db.delete('companionCaptions', captions._id)
}

async function disconnectScreen(ctx: MutationCtx, screen: Doc<'companionScreens'>) {
    const device = screen.deviceId && (await ctx.db.get('companionDevices', screen.deviceId))
    if (device && device.screenId === screen._id) {
        await ctx.db.patch('companionDevices', device._id, { screenId: undefined, receivesSideband: false })
        await clearCaptions(ctx, device._id)
    }
    await ctx.db.delete('companionScreens', screen._id)
}

export const createScreen = mutation({
    args: { viewerToken: v.string(), pairingToken: v.string() },
    handler: async (ctx, { viewerToken, pairingToken }) => {
        if (viewerToken === pairingToken) throw new ConvexError('Invalid companion tokens.')
        const [viewerHash, pairingHash] = await Promise.all([tokenHash(viewerToken), tokenHash(pairingToken)])
        const existing = await ctx.db
            .query('companionScreens')
            .withIndex('by_viewer', (q) => q.eq('viewerHash', viewerHash))
            .unique()
        if (existing) return
        const inUse = await ctx.db
            .query('companionScreens')
            .withIndex('by_pairing', (q) => q.eq('pairingHash', pairingHash))
            .unique()
        if (inUse) throw new ConvexError('Generate a new code and try again.')
        const expiresAt = Date.now() + pairingLifetime
        const screenId = await ctx.db.insert('companionScreens', { viewerHash, pairingHash, expiresAt })
        await ctx.scheduler.runAt(expiresAt, internal.companion.expireScreen, { screenId })
    }
})

export const expireScreen = internalMutation({
    args: { screenId: v.id('companionScreens') },
    handler: async (ctx, { screenId }) => {
        const screen = await ctx.db.get('companionScreens', screenId)
        if (screen && !screen.deviceId) await ctx.db.delete('companionScreens', screenId)
    }
})

export const screen = query({
    args: { viewerToken: v.string() },
    handler: async (ctx, { viewerToken }) => {
        const screen = await findScreen(ctx, viewerToken)
        if (!screen) return null
        if (!screen.deviceId) return { paired: false as const }
        const device = await ctx.db.get('companionDevices', screen.deviceId)
        if (!device || device.screenId !== screen._id) return null
        const call = device.call?.ended === false ? device.call : undefined
        const live = call && (await findCaptions(ctx, device._id))
        return {
            paired: true as const,
            screenId: screen._id,
            theme: device.theme,
            call: call
                ? {
                      startedAt: call.issuedAt,
                      status: live ? live.status : ('connecting' as const),
                      captions: live ? captionTurns(live.fragments) : [],
                      sources: live?.sources ?? [],
                      card: live?.presentation?.card ?? null
                  }
                : null
        }
    }
})

export const forgetScreen = mutation({
    args: { viewerToken: v.string() },
    handler: async (ctx, { viewerToken }) => {
        const screen = await findScreen(ctx, viewerToken)
        if (screen) await disconnectScreen(ctx, screen)
    }
})

export const pairScreen = mutation({
    args: { deviceToken: v.string(), pairingToken: v.string(), theme, version: v.number() },
    handler: async (ctx, { deviceToken, pairingToken, theme, version }) => {
        const [keyHash, pairingHash] = await Promise.all([tokenHash(deviceToken), tokenHash(pairingToken)])
        const screen = await ctx.db
            .query('companionScreens')
            .withIndex('by_pairing', (q) => q.eq('pairingHash', pairingHash))
            .unique()
        const device = await ctx.db
            .query('companionDevices')
            .withIndex('by_key', (q) => q.eq('keyHash', keyHash))
            .unique()
        if (screen?.deviceId && screen.deviceId === device?._id && device?.screenId === screen._id) return
        if (!screen || screen.deviceId || screen.expiresAt <= Date.now()) throw new ConvexError('This code expired. Get a new code on the web.')
        const deviceId = device?._id ?? (await ctx.db.insert('companionDevices', { keyHash, theme, themeVersion: version, receivesSideband: false }))
        if (device?.screenId) await ctx.db.delete('companionScreens', device.screenId)
        await clearCaptions(ctx, deviceId)
        await ctx.db.patch('companionDevices', deviceId, {
            ...(device && device.themeVersion > version ? {} : { theme, themeVersion: version }),
            screenId: screen._id,
            receivesSideband: device?.call?.ended === false
        })
        await ctx.db.patch('companionScreens', screen._id, { deviceId })
    }
})

export const syncTheme = mutation({
    args: { deviceToken: v.string(), theme, version: v.number() },
    handler: async (ctx, { deviceToken, theme, version }) => {
        const device = await findDevice(ctx, deviceToken)
        if (!device) return false
        if (device.themeVersion <= version && device.theme !== theme) {
            await ctx.db.patch('companionDevices', device._id, { theme, themeVersion: version })
        } else if (device.themeVersion < version) {
            await ctx.db.patch('companionDevices', device._id, { themeVersion: version })
        }
        return !!device.screenId
    }
})

export const unpairDevice = mutation({
    args: { deviceToken: v.string() },
    handler: async (ctx, { deviceToken }) => {
        const device = await findDevice(ctx, deviceToken)
        const screen = device?.screenId && (await ctx.db.get('companionScreens', device.screenId))
        if (screen) await disconnectScreen(ctx, screen)
    }
})

export const markCall = mutation({
    args: { secret: v.string(), deviceToken: v.string(), sessionId: v.string(), issuedAt: v.number(), ended: v.boolean() },
    handler: async (ctx, { secret, deviceToken, sessionId, issuedAt, ended }) => {
        authenticate(secret)
        if (!sessionPattern.test(sessionId) || issuedAt + callLifetime <= Date.now()) return
        const keyHash = await tokenHash(deviceToken)
        const device = await ctx.db
            .query('companionDevices')
            .withIndex('by_key', (q) => q.eq('keyHash', keyHash))
            .unique()
        const previous = device?.call
        if (previous && (previous.id === sessionId ? previous.ended || !ended : previous.issuedAt >= issuedAt)) return
        const call = { id: sessionId, issuedAt, ended }
        const deviceId =
            device?._id ??
            (await ctx.db.insert('companionDevices', {
                keyHash,
                theme: 'evergreen',
                themeVersion: 0,
                call,
                receivesSideband: false
            }))
        if (device) {
            await clearCaptions(ctx, deviceId)
            await ctx.db.patch('companionDevices', deviceId, { call, receivesSideband: !ended && !!device.screenId })
        }
        if (previous?.id !== sessionId) {
            await ctx.scheduler.runAt(issuedAt + callLifetime, internal.companion.expireCall, { deviceId, sessionId })
        }
    }
})

async function finishCall(ctx: MutationCtx, device: Doc<'companionDevices'> | null, sessionId: string) {
    if (!device?.call || device.call.id !== sessionId || device.call.ended) return
    await clearCaptions(ctx, device._id)
    await ctx.db.patch('companionDevices', device._id, {
        call: { ...device.call, ended: true },
        receivesSideband: false
    })
}

export const expireCall = internalMutation({
    args: { deviceId: v.id('companionDevices'), sessionId: v.string() },
    handler: async (ctx, { deviceId, sessionId }) => {
        const device = await ctx.db.get('companionDevices', deviceId)
        if (device?.call?.id !== sessionId) return
        await clearCaptions(ctx, deviceId)
        await ctx.db.patch('companionDevices', deviceId, { call: undefined, receivesSideband: false })
    }
})

export const sidebandCalls = query({
    args: { secret: v.string() },
    handler: async (ctx, { secret }) => {
        authenticate(secret)
        const devices = await ctx.db
            .query('companionDevices')
            .withIndex('by_sideband', (q) => q.eq('receivesSideband', true))
            .collect()
        const calls = await Promise.all(
            devices.map(async ({ _id, call, screenId }) => {
                if (!call || call.ended || !screenId) return null
                const viewers = await presence.listRoom(ctx, screenId, true, 1)
                return viewers.length ? { deviceId: _id, screenId, sessionId: call.id } : null
            })
        )
        return calls.filter((call) => call !== null)
    }
})

export const updateSideband = mutation({
    args: {
        secret: v.string(),
        deviceId: v.id('companionDevices'),
        screenId: v.id('companionScreens'),
        sessionId: v.string(),
        status: v.optional(connection),
        fragments: v.optional(v.array(fragment)),
        sources: v.optional(v.array(source)),
        presentation: v.optional(presentation),
        ended: v.optional(v.boolean())
    },
    handler: async (ctx, { secret, deviceId, screenId, sessionId, status, fragments, sources, presentation, ended }) => {
        authenticate(secret)
        const device = await ctx.db.get('companionDevices', deviceId)
        if (!device?.receivesSideband || device.call?.id !== sessionId || device.screenId !== screenId) return
        if (ended) return finishCall(ctx, device, sessionId)
        const current = await findCaptions(ctx, deviceId)
        const update = {
            status: status ?? current?.status ?? ('connecting' as const),
            fragments: fragments ? retainFragments(current?.fragments ?? [], fragments.slice(0, 64)) : (current?.fragments ?? []),
            sources: sources?.length ? retainSources(current?.sources ?? [], sources.slice(0, 8)) : current?.sources,
            presentation: presentation && presentation.through >= (current?.presentation?.through ?? -1) ? presentation : current?.presentation
        }
        if (current) await ctx.db.patch('companionCaptions', current._id, update)
        else await ctx.db.insert('companionCaptions', { deviceId, ...update })
    }
})

export const sidebandSnapshot = query({
    args: { secret: v.string(), deviceId: v.id('companionDevices'), screenId: v.id('companionScreens'), sessionId: v.string() },
    handler: async (ctx, { secret, deviceId, screenId, sessionId }) => {
        authenticate(secret)
        const device = await ctx.db.get('companionDevices', deviceId)
        if (!device?.receivesSideband || device.call?.id !== sessionId || device.screenId !== screenId) return null
        const current = await findCaptions(ctx, deviceId)
        return { presentation: current?.presentation, fragments: current?.fragments ?? [] }
    }
})
