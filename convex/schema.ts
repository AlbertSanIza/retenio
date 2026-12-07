import { defineSchema, defineTable } from 'convex/server'
import { v } from 'convex/values'

export const companionTheme = v.union(v.literal('evergreen'), v.literal('midnight'), v.literal('plum'))

export default defineSchema({
    companionPairs: defineTable({
        screenId: v.string(),
        deviceId: v.string(),
        theme: companionTheme
    })
        .index('by_screen', ['screenId'])
        .index('by_device', ['deviceId'])
})
