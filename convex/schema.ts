import { defineSchema, defineTable } from 'convex/server'
import { v } from 'convex/values'

import { connection, fragment, presentation, source } from './companionTypes'

export const THEME = v.union(v.literal('Evergreen'), v.literal('Midnight'), v.literal('Plum'))

export default defineSchema({
    devices: defineTable({
        deviceId: v.string(),
        theme: THEME
    }).index('by_device', ['deviceId']),
    pairs: defineTable({
        screenId: v.string(),
        deviceId: v.id('devices')
    })
        .index('by_screen', ['screenId'])
        .index('by_device', ['deviceId']),
    companionCalls: defineTable({
        deviceId: v.id('devices'),
        sessionId: v.string(),
        issuedAt: v.number(),
        ended: v.boolean(),
        feed: v.optional(
            v.object({
                pairId: v.id('pairs'),
                status: connection,
                fragments: v.array(fragment),
                sources: v.optional(v.array(source)),
                presentation: v.optional(presentation)
            })
        )
    })
        .index('by_device', ['deviceId'])
        .index('by_ended', ['ended'])
})
