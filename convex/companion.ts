import { ConvexError, v } from 'convex/values'
import { companionIdPattern } from '../lib/companion/protocol'
import { mutation, query, type QueryCtx } from './_generated/server'
import { THEME } from './schema'

export const screen = query({
    args: { screenId: v.string() },
    handler: async (ctx, { screenId }) => (await pairForScreen(ctx, screenId))?.theme ?? null
})

export const pairScreen = mutation({
    args: { screenId: v.string(), deviceId: v.string(), theme: THEME },
    handler: async (ctx, { screenId, deviceId, theme }) => {
        if (!companionIdPattern.test(screenId) || !companionIdPattern.test(deviceId)) throw new ConvexError('Invalid companion ID.')

        const [screenPair, devicePair] = await Promise.all([pairForScreen(ctx, screenId), pairForDevice(ctx, deviceId)])
        if (devicePair && devicePair._id !== screenPair?._id) await ctx.db.delete('companionPairs', devicePair._id)

        const pair = { screenId, deviceId, theme }
        if (screenPair) await ctx.db.patch('companionPairs', screenPair._id, pair)
        else await ctx.db.insert('companionPairs', pair)
    }
})

export const syncTheme = mutation({
    args: { deviceId: v.string(), theme: THEME },
    handler: async (ctx, { deviceId, theme }) => {
        const pair = await pairForDevice(ctx, deviceId)
        if (!pair) {
            return false
        }
        if (pair.theme !== theme) {
            await ctx.db.patch('companionPairs', pair._id, { theme })
        }
        return true
    }
})

export const unpairScreen = mutation({
    args: { screenId: v.string() },
    handler: async (ctx, { screenId }) => {
        const pair = await pairForScreen(ctx, screenId)
        if (pair) {
            await ctx.db.delete('companionPairs', pair._id)
        }
    }
})

export const unpairDevice = mutation({
    args: { deviceId: v.string() },
    handler: async (ctx, { deviceId }) => {
        const pair = await pairForDevice(ctx, deviceId)
        if (pair) {
            await ctx.db.delete('companionPairs', pair._id)
        }
    }
})

function pairForScreen(ctx: QueryCtx, screenId: string) {
    return ctx.db
        .query('companionPairs')
        .withIndex('by_screen', (q) => q.eq('screenId', screenId))
        .unique()
}

function pairForDevice(ctx: QueryCtx, deviceId: string) {
    return ctx.db
        .query('companionPairs')
        .withIndex('by_device', (q) => q.eq('deviceId', deviceId))
        .unique()
}
