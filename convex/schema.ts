import { defineSchema, defineTable } from 'convex/server'
import { v } from 'convex/values'

export const companionTheme = v.union(v.literal('evergreen'), v.literal('midnight'), v.literal('plum'))

export default defineSchema({
    tasks: defineTable({
        text: v.string(),
        isCompleted: v.boolean()
    }),
    companionScreens: defineTable({
        viewerHash: v.string(),
        pairingHash: v.optional(v.string()),
        expiresAt: v.number(),
        deviceId: v.optional(v.id('companionDevices'))
    })
        .index('by_viewer', ['viewerHash'])
        .index('by_pairing', ['pairingHash']),
    companionDevices: defineTable({
        keyHash: v.string(),
        theme: companionTheme,
        themeVersion: v.number(),
        screenId: v.optional(v.id('companionScreens'))
    }).index('by_key', ['keyHash'])
})
