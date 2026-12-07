import { v } from 'convex/values'
import { mutation, query, type QueryCtx } from './_generated/server'

export const theme = query({
    args: { screenId: v.string() },
    handler: async (ctx, { screenId }) => (await pairForScreen(ctx, screenId))?.theme ?? null
})

export const unpair = mutation({
    args: { screenId: v.string() },
    handler: async (ctx, { screenId }) => {
        const pair = await pairForScreen(ctx, screenId)
        if (pair) {
            await ctx.db.delete('companionPairs', pair._id)
        }
    }
})

export function pairForScreen(ctx: QueryCtx, screenId: string) {
    return ctx.db
        .query('companionPairs')
        .withIndex('by_screen', (q) => q.eq('screenId', screenId))
        .unique()
}
