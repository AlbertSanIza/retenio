import { expect, test } from 'bun:test'
import { readSources, retainSources } from './sources'

test('reads safe citations from a completed delegated answer', () => {
    const item = {
        type: 'message',
        role: 'assistant',
        status: 'completed',
        content: [
            {
                type: 'output_text',
                annotations: [
                    { type: 'url_citation', url: 'https://www.openai.com', title: ' OpenAI ' },
                    { type: 'url_citation', url: 'https://www.openai.com/' },
                    { type: 'url_citation', url: 'https://example.org/lesson' },
                    { type: 'url_citation', url: 'javascript:alert(1)' },
                    { type: 'url_citation', url: 'https://example.org@evil.invalid/' },
                    { type: 'file_citation', file_id: 'file_1' }
                ]
            }
        ]
    }
    const completed = { type: 'response.event', event: { type: 'response.output_item.done', item } }
    expect(readSources(completed)).toEqual([
        { url: 'https://www.openai.com/', title: 'OpenAI' },
        { url: 'https://example.org/lesson', title: 'example.org' }
    ])
    expect(readSources({ ...completed, event: { ...completed.event, item: { ...item, status: 'incomplete' } } })).toEqual([])
    expect(readSources({ ...completed, event: { ...completed.event, type: 'response.output_item.added' } })).toEqual([])
})

test('retains recent citations and ignores replayed sources', () => {
    const sources = Array.from({ length: 9 }, (_, i) => ({ url: `https://example.org/${i}`, title: `Lesson ${i}` }))
    expect(retainSources([], sources)).toEqual(sources.slice(1))
    expect(retainSources(sources.slice(0, 3), sources.slice(1, 3))).toEqual(sources.slice(0, 3))
})
