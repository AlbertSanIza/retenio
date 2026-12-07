import { v } from 'convex/values'

import { mutation } from './_generated/server'
import { deviceById } from './get'
import { THEME } from './schema'

export const theme = mutation({
    args: { deviceId: v.string(), theme: THEME },
    handler: async (ctx, { deviceId, theme }) => {
        const device = await deviceById(ctx, deviceId)
        if (device) {
            await ctx.db.patch('devices', device._id, { theme })
        } else {
            await ctx.db.insert('devices', { deviceId, theme })
        }
    }
})
