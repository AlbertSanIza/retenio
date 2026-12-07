import { v } from 'convex/values'

import { query, type QueryCtx } from './_generated/server'

export const theme = query({
    args: { screenId: v.string() },
    handler: async (ctx, { screenId }) => (await pairForScreen(ctx, screenId))?.theme ?? null
})

export const screenId = query({
    args: { deviceId: v.string() },
    handler: async (ctx, { deviceId }) => (await pairForDevice(ctx, deviceId))?.screenId ?? null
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
