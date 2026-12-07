import { ConvexError, v } from 'convex/values'

import { mutation } from './_generated/server'
import { clearCallFeed } from './companionAccess'
import { deviceById, pairForDevice, pairForScreen } from './get'
import { THEME } from './schema'

export const pair = mutation({
    args: { screenId: v.string(), deviceId: v.string(), theme: THEME },
    handler: async (ctx, { screenId, deviceId, theme }) => {
        const device = await deviceById(ctx, deviceId)
        const deviceRowId = device?._id ?? (await ctx.db.insert('devices', { deviceId, theme }))
        const [screenPair, devicePair] = await Promise.all([pairForScreen(ctx, screenId), pairForDevice(ctx, deviceRowId)])
        if (devicePair && devicePair._id !== screenPair?._id) {
            await ctx.db.delete('pairs', devicePair._id)
            await clearCallFeed(ctx, deviceRowId)
        }
        const pair = { screenId, deviceId: deviceRowId }
        if (screenPair) {
            if (screenPair.deviceId !== deviceRowId) {
                await clearCallFeed(ctx, screenPair.deviceId)
            }
            await ctx.db.patch('pairs', screenPair._id, pair)
        } else {
            await ctx.db.insert('pairs', pair)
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
        const device = deviceId === undefined ? null : await deviceById(ctx, deviceId)
        const pair = deviceId === undefined ? await pairForScreen(ctx, id) : device && (await pairForDevice(ctx, device._id))
        if (pair) {
            await ctx.db.delete('pairs', pair._id)
            await clearCallFeed(ctx, pair.deviceId)
        }
    }
})
