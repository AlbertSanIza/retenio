import { z } from 'zod'

export type Source = { url: string; title: string }

const completedMessage = z.object({
    type: z.literal('response.event'),
    event: z.object({
        type: z.literal('response.output_item.done'),
        item: z.object({
            type: z.literal('message'),
            role: z.literal('assistant'),
            status: z.literal('completed'),
            content: z.array(z.unknown())
        })
    })
})

const outputText = z.object({ type: z.literal('output_text'), annotations: z.array(z.unknown()) })
const citation = z.object({ type: z.literal('url_citation'), url: z.string(), title: z.string().optional() })

export function retainSources(current: Source[], incoming: Source[]): Source[] {
    const sources = new Map(current.map((source) => [source.url, source]))
    for (const source of incoming) {
        if (source.url.length > 2048) {
            continue
        }
        try {
            const url = new URL(source.url)
            if (!['https:', 'http:'].includes(url.protocol) || url.username || url.password || url.href.length > 2048) {
                continue
            }
            const title = source.title.trim().slice(0, 180) || url.hostname
            if (!sources.has(url.href)) {
                sources.set(url.href, { url: url.href, title })
            }
        } catch {
            continue
        }
    }
    return [...sources.values()].slice(-8)
}

export function readSources(event: unknown): Source[] {
    const message = completedMessage.safeParse(event)
    if (!message.success) {
        return []
    }
    const sources: Source[] = []
    for (const part of message.data.event.item.content) {
        const text = outputText.safeParse(part)
        if (!text.success) {
            continue
        }
        for (const annotation of text.data.annotations) {
            const result = citation.safeParse(annotation)
            if (result.success) {
                sources.push({ url: result.data.url, title: result.data.title ?? '' })
            }
        }
    }
    return retainSources([], sources)
}
