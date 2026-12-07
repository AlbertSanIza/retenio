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
export const source = v.object({ url: v.string(), title: v.string() })
const visual = v.object({ url: v.string(), source: v.string(), caption: v.string() })
export const presentation = v.object({
    through: v.number(),
    card: v.union(
        v.null(),
        v.object({
            kind: v.literal('quiz'),
            question: v.string(),
            choices: v.array(v.string()),
            questionEnd: v.number(),
            hint: v.optional(v.string()),
            answer: v.optional(v.string())
        }),
        v.object({ kind: v.literal('options'), title: v.string(), choices: v.array(v.string()) }),
        v.object({ kind: v.literal('images'), title: v.string(), images: v.optional(v.array(visual)) })
    )
})
