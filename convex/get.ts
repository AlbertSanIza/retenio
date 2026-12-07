import { ConvexError, v } from 'convex/values'

import type { Id } from './_generated/dataModel'
import { query, type QueryCtx } from './_generated/server'

export const pair = query({
    args: { deviceId: v.optional(v.string()), screenId: v.optional(v.string()) },
    handler: async (ctx, { deviceId, screenId }) => {
        const id = deviceId ?? screenId
        if (id === undefined || (deviceId !== undefined && screenId !== undefined)) {
            throw new ConvexError('Provide either a device ID or a screen ID.')
        }
        if (deviceId !== undefined) {
            const device = await deviceById(ctx, id)
            if (!device) {
                return null
            }
            const pair = await pairForDevice(ctx, device._id)
            return pair && { ...pair, theme: device.theme }
        }

        const pair = await pairForScreen(ctx, id)
        if (!pair) {
            return null
        }
        const device = await ctx.db.get('devices', pair.deviceId)
        return device ? { screenId: pair.screenId, theme: device.theme } : null
    }
})

export function deviceById(ctx: QueryCtx, deviceId: string) {
    return ctx.db
        .query('devices')
        .withIndex('by_device', (q) => q.eq('deviceId', deviceId))
        .unique()
}

export function pairForDevice(ctx: QueryCtx, deviceId: Id<'devices'>) {
    return ctx.db
        .query('pairs')
        .withIndex('by_device', (q) => q.eq('deviceId', deviceId))
        .unique()
}

export function pairForScreen(ctx: QueryCtx, screenId: string) {
    return ctx.db
        .query('pairs')
        .withIndex('by_screen', (q) => q.eq('screenId', screenId))
        .unique()
}
