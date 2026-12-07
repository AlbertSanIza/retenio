import { ConvexError, v } from 'convex/values'
import { pairingLifetime, tokenPattern } from '../lib/companion/protocol'
import { internal } from './_generated/api'
import type { Doc } from './_generated/dataModel'
import { internalMutation, mutation, query, type MutationCtx, type QueryCtx } from './_generated/server'
import { companionTheme } from './schema'

async function tokenHash(token: string) {
    if (!tokenPattern.test(token)) throw new ConvexError('Invalid companion token.')
    const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(token))
    return Array.from(new Uint8Array(digest), (byte) => byte.toString(16).padStart(2, '0')).join('')
}

async function findScreen(ctx: QueryCtx, viewerToken: string) {
    const viewerHash = await tokenHash(viewerToken)
    return ctx.db
        .query('companionScreens')
        .withIndex('by_viewer', (q) => q.eq('viewerHash', viewerHash))
        .unique()
}

async function findDevice(ctx: QueryCtx, deviceToken: string) {
    const keyHash = await tokenHash(deviceToken)
    return ctx.db
        .query('companionDevices')
        .withIndex('by_key', (q) => q.eq('keyHash', keyHash))
        .unique()
}

async function disconnectScreen(ctx: MutationCtx, screen: Doc<'companionScreens'>) {
    const device = screen.deviceId && (await ctx.db.get('companionDevices', screen.deviceId))
    if (device && device.screenId === screen._id) {
        await ctx.db.patch('companionDevices', device._id, { screenId: undefined })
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
        return { paired: true as const, theme: device.theme }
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
    args: { deviceToken: v.string(), pairingToken: v.string(), theme: companionTheme, version: v.number() },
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
        const deviceId = device?._id ?? (await ctx.db.insert('companionDevices', { keyHash, theme, themeVersion: version }))
        if (device?.screenId) await ctx.db.delete('companionScreens', device.screenId)
        await ctx.db.patch('companionDevices', deviceId, {
            ...(device && device.themeVersion > version ? {} : { theme, themeVersion: version }),
            screenId: screen._id
        })
        await ctx.db.patch('companionScreens', screen._id, { deviceId })
    }
})

export const syncTheme = mutation({
    args: { deviceToken: v.string(), theme: companionTheme, version: v.number() },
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
