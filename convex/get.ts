import { v } from 'convex/values'

import { query, type QueryCtx } from './_generated/server'

export const pair = query({
    args: { screenId: v.string() },
    handler: async (ctx, { screenId }) => {
        const pair = await pairForScreen(ctx, screenId)
        if (!pair) {
            return null
        }
        const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(pair.deviceId))
        const fingerprint = Array.from(new Uint8Array(digest), (byte) => byte.toString(16).padStart(2, '0')).join('')
        return { devicePublicId: `device_${fingerprint}`, theme: pair.theme }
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
