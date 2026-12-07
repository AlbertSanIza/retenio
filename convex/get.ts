import { ConvexError, v } from 'convex/values'

import { query, type QueryCtx } from './_generated/server'

export const pair = query({
    args: { deviceId: v.optional(v.string()), screenId: v.optional(v.string()) },
    handler: async (ctx, { deviceId, screenId }) => {
        const id = deviceId ?? screenId
        if (id === undefined || (deviceId !== undefined && screenId !== undefined)) {
            throw new ConvexError('Provide either a device ID or a screen ID.')
        }
        if (deviceId !== undefined) {
            return pairForDevice(ctx, id)
        }

        const pair = await pairForScreen(ctx, id)
        return pair ? { screenId: pair.screenId, theme: pair.theme } : null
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
