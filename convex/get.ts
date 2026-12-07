import { v } from 'convex/values'

import { query, type QueryCtx } from './_generated/server'

export const pair = query({
    args: { screenId: v.string() },
    handler: async (ctx, { screenId }) => {
        const pair = await pairForScreen(ctx, screenId)
        if (!pair) {
            return null
        }
        return { theme: pair.theme }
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
