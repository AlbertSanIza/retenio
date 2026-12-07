import { v } from 'convex/values'

export const theme = v.union(v.literal('evergreen'), v.literal('midnight'), v.literal('plum'))
export const speaker = v.union(v.literal('user'), v.literal('retenio'))
export const connection = v.union(v.literal('connecting'), v.literal('live'), v.literal('reconnecting'))
export const caption = v.object({
    speaker,
    start: v.number(),
    end: v.number(),
    text: v.string()
})
export const fragment = v.object({
    id: v.string(),
    caption
})
