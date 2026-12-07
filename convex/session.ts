import { ConvexError, v } from 'convex/values'

import { mutation, type QueryCtx } from './_generated/server'
import { THEME } from './schema'

export const pair = mutation({
    args: { screenId: v.string(), deviceId: v.string(), theme: THEME },
    handler: async (ctx, { screenId, deviceId, theme }) => {
        const companionIdPattern = /^[a-f0-9]{64}$/
        if (!companionIdPattern.test(screenId) || !companionIdPattern.test(deviceId)) {
            throw new ConvexError('Invalid companion ID.')
        }

        const [screenPair, devicePair] = await Promise.all([pairForScreen(ctx, screenId), pairForDevice(ctx, deviceId)])
        if (devicePair && devicePair._id !== screenPair?._id) {
            await ctx.db.delete('companionPairs', devicePair._id)
        }

        const pair = { screenId, deviceId, theme }
        if (screenPair) {
            await ctx.db.patch('companionPairs', screenPair._id, pair)
        } else {
            await ctx.db.insert('companionPairs', pair)
        }
    }
})

export const unpair = mutation({
    args: { deviceId: v.optional(v.string()), screenId: v.optional(v.string()) },
    handler: async (ctx, { deviceId, screenId }) => {
        const id = deviceId ?? screenId
        if (id === undefined || (deviceId !== undefined && screenId !== undefined)) {
            throw new ConvexError('Provide either a device ID or a screen ID.')
        }

        const pair = await (deviceId === undefined ? pairForScreen(ctx, id) : pairForDevice(ctx, id))
        if (pair) {
            await ctx.db.delete('companionPairs', pair._id)
        }
    }
})

export function pairForDevice(ctx: QueryCtx, deviceId: string) {
    return ctx.db
        .query('companionPairs')
        .withIndex('by_device', (q) => q.eq('deviceId', deviceId))
        .unique()
}

export function pairForScreen(ctx: QueryCtx, screenId: string) {
    return ctx.db
        .query('companionPairs')
        .withIndex('by_screen', (q) => q.eq('screenId', screenId))
        .unique()
}
