import { v } from 'convex/values'

import { mutation } from './_generated/server'
import { THEME } from './schema'
import { pairForDevice } from './session'

export const theme = mutation({
    args: { deviceId: v.string(), theme: THEME },
    handler: async (ctx, { deviceId, theme }) => {
        const pair = await pairForDevice(ctx, deviceId)
        if (!pair) {
            return false
        }
        if (pair.theme !== theme) {
            await ctx.db.patch('companionPairs', pair._id, { theme })
        }
        return true
    }
})
