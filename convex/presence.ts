import { ConvexError, v } from 'convex/values'
import { mutation, query } from './_generated/server'
import { findScreen, presence, sha256 } from './companionAccess'

export const heartbeat = mutation({
    args: { roomId: v.string(), userId: v.string(), sessionId: v.string(), interval: v.number() },
    handler: async (ctx, { roomId, userId, sessionId, interval }) => {
        const screen = await findScreen(ctx, userId)
        if (!screen?.deviceId || screen._id !== roomId || sessionId.length > 240) {
            // The browser may send one last heartbeat while it receives the unpair update.
            return { roomToken: '', sessionToken: '' }
        }
        const device = await ctx.db.get('companionDevices', screen.deviceId)
        if (device?.screenId !== screen._id) return { roomToken: '', sessionToken: '' }
        const sessionHash = await sha256(`${screen.viewerHash}:${sessionId}`)
        return presence.heartbeat(ctx, screen._id, 'screen', sessionHash, interval === 5_000 ? 5_000 : 10_000)
    }
})

export const list = query({
    args: { roomToken: v.string() },
    handler: (ctx, { roomToken }) => presence.list(ctx, roomToken, 1)
})

export const disconnect = mutation({
    args: { sessionToken: v.string() },
    handler: async (ctx, { sessionToken }) => {
        if (sessionToken.length > 256) throw new ConvexError('Invalid presence token.')
        if (sessionToken) await presence.disconnect(ctx, sessionToken)
    }
})
