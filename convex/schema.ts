import { defineSchema, defineTable } from 'convex/server'
import { v } from 'convex/values'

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
        .index('by_device', ['deviceId'])
})
