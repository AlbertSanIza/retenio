import { ConvexError, v } from 'convex/values'

import { mutation, query } from './_generated/server'
import { presence } from './companionAccess'
import { pairForScreen } from './get'

export const heartbeat = mutation({
    args: { roomId: v.string(), userId: v.string(), sessionId: v.string(), interval: v.number() },
    handler: async (ctx, { roomId, userId: screenId, sessionId, interval }) => {
        const pair = await pairForScreen(ctx, screenId)
        if (!pair || pair._id !== roomId || sessionId.length > 240) {
            return { roomToken: '', sessionToken: '' }
        }
        return presence.heartbeat(ctx, pair._id, 'screen', sessionId, interval === 5_000 ? 5_000 : 10_000)
    }
})

export const list = query({
    args: { roomToken: v.string() },
    handler: (ctx, { roomToken }) => presence.list(ctx, roomToken, 1)
})

export const disconnect = mutation({
    args: { sessionToken: v.string() },
    handler: async (ctx, { sessionToken }) => {
        if (sessionToken.length > 256) {
            throw new ConvexError('Invalid presence token.')
        }
        if (sessionToken) {
            await presence.disconnect(ctx, sessionToken)
        }
    }
})
