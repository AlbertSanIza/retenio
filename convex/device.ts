import { ConvexError, v } from 'convex/values'
import { mutation, type QueryCtx } from './_generated/server'
import { THEME } from './schema'
import { pairForScreen } from './screen'

export const pair = mutation({
    args: { screenId: v.string(), deviceId: v.string(), theme: THEME },
    handler: async (ctx, { screenId, deviceId, theme }) => {
        const companionIdPattern = /^[a-f0-9]{64}$/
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

export const unpair = mutation({
    args: { deviceId: v.string() },
    handler: async (ctx, { deviceId }) => {
        const pair = await pairForDevice(ctx, deviceId)
        if (pair) {
            await ctx.db.delete('companionPairs', pair._id)
        }
    }
})

function pairForDevice(ctx: QueryCtx, deviceId: string) {
    return ctx.db
        .query('companionPairs')
        .withIndex('by_device', (q) => q.eq('deviceId', deviceId))
        .unique()
}
