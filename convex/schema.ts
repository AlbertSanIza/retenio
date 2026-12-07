import { defineSchema, defineTable } from 'convex/server'
import { v } from 'convex/values'
import { connection, fragment, presentation, source, theme } from './companionTypes'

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
        theme,
        themeVersion: v.number(),
        screenId: v.optional(v.id('companionScreens')),
        call: v.optional(v.object({ id: v.string(), issuedAt: v.number(), ended: v.boolean() })),
        receivesSideband: v.boolean()
    })
        .index('by_key', ['keyHash'])
        .index('by_sideband', ['receivesSideband']),
    companionCaptions: defineTable({
        deviceId: v.id('companionDevices'),
        status: connection,
        fragments: v.array(fragment),
        sources: v.optional(v.array(source)),
        presentation: v.optional(presentation)
    }).index('by_device', ['deviceId'])
})
