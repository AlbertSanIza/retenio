import { expect, spyOn, test } from 'bun:test'
import { findVisualReferences, readVisualReferences } from './display-model'
import { buildDisplaySpec } from './display-spec'
import { applyDisplayPlan, type DisplayUpdate, type Presentation } from './presentation'
import type { Caption } from './protocol'

const question: Caption = { speaker: 'retenio', start: 5, end: 900, text: 'Which planet is red? A, Earth. B, Mars.' }
const request: Caption = { speaker: 'user', start: 1000, end: 1450, text: 'Wait, can I have a hint?' }
const hint: Caption = { speaker: 'retenio', start: 1550, end: 2200, text: 'Think of the planet with a rusty surface.' }
const reveal: Caption = { speaker: 'user', start: 2400, end: 2780, text: 'Okay, please tell me.' }
const answer: Caption = { speaker: 'retenio', start: 3020, end: 3400, text: 'The answer is Mars.' }

function applyDisplayAction(current: Presentation | undefined, update: DisplayUpdate, turns: Caption[]) {
    return applyDisplayPlan(current, { updates: [update], layout: null }, turns)
}

test('quiz shows spoken choices, and keeps the answer hidden through a hint', () => {
    const card = applyDisplayAction(undefined, { kind: 'quiz', turn: 5, text: 'Which planet is red?', choices: ['A, Earth', 'B, Mars', 'C, Mercury'] }, [
        question
    ])!
    expect(card.panels.Quiz).toEqual({ question: 'Which planet is red?', choices: ['A, Earth', 'B, Mars'], questionEnd: 900 })
    expect(applyDisplayAction(card, { kind: 'answer', turn: 1550, text: 'Mars', choices: [] }, [question, request, hint])).toBeUndefined()
    const withHint = applyDisplayAction(card, { kind: 'hint', turn: 1550, text: 'Think of the planet with a rusty surface.', choices: [] }, [
        question,
        request,
        hint
    ])!
    expect(withHint.panels.Quiz).toMatchObject({ hint: 'Think of the planet with a rusty surface.' })
    expect(withHint.panels.Quiz).not.toHaveProperty('answer')
    expect(
        applyDisplayAction(withHint, { kind: 'answer', turn: 3020, text: 'Mars', choices: [] }, [question, request, hint, reveal, answer])?.panels.Quiz
    ).toMatchObject({ answer: 'Mars' })
})

test('an answer cannot use the question itself or a stale utterance', () => {
    const partial = { ...question, text: 'Which planet' }
    expect(applyDisplayAction(undefined, { kind: 'quiz', turn: 5, text: 'Which planet', choices: [] }, [partial])).toBeUndefined()
    const card = applyDisplayAction(undefined, { kind: 'quiz', turn: 5, text: 'Which planet is red?', choices: [] }, [question])!
    expect(applyDisplayAction(card, { kind: 'answer', turn: 5, text: 'Mars', choices: [] }, [question])).toBeUndefined()
    expect(applyDisplayAction(card, { kind: 'answer', turn: 3020, text: 'Mars', choices: [] }, [question, answer])).toBeUndefined()
})

test('adds quiz choices spoken in a separate caption turn', () => {
    const standaloneQuestion = { ...question, text: 'Which planet is red?' }
    const choices: Caption = { speaker: 'retenio', start: 1200, end: 2100, text: 'A, Earth. B, Mars.' }
    const card = applyDisplayAction(undefined, { kind: 'quiz', turn: 5, text: standaloneQuestion.text, choices: [] }, [standaloneQuestion])!
    expect(
        applyDisplayAction(card, { kind: 'choices', turn: 1200, text: '', choices: ['A, Earth', 'B, Mars'] }, [standaloneQuestion, choices])?.panels.Quiz
    ).toMatchObject({ question: standaloneQuestion.text, choices: ['A, Earth', 'B, Mars'], questionEnd: 2100 })
})

test('options reflect spoken choices and image searches require a caller turn', () => {
    expect(applyDisplayAction(undefined, { kind: 'options', turn: 5, text: 'Planets', choices: ['Earth', 'Mars'] }, [question])?.panels.Options).toEqual({
        title: 'Planets',
        choices: ['Earth', 'Mars']
    })
    expect(applyDisplayAction(undefined, { kind: 'images', turn: 5, text: 'Mars', choices: [] }, [question])).toBeUndefined()
    const correction: Caption = { speaker: 'user', start: 1000, end: 1900, text: 'Show me Mars. Actually show me Saturn.' }
    expect(applyDisplayAction(undefined, { kind: 'images', turn: 1000, text: 'Saturn', choices: [] }, [correction])?.panels.ImageGallery).toEqual({
        title: 'Saturn',
        requestedAt: 1900
    })
})

test('lays out a live quiz, requested diagram, and spoken notes together', () => {
    const diagram: Caption = { speaker: 'user', start: 910, end: 1100, text: 'Put a Mars diagram alongside that question.' }
    const notes: Caption = { speaker: 'retenio', start: 1200, end: 1500, text: 'Mars has a thin atmosphere.' }
    const presentation = applyDisplayPlan(
        undefined,
        {
            updates: [
                { kind: 'quiz', turn: 5, text: 'Which planet is red?', choices: ['A, Earth', 'B, Mars'] },
                { kind: 'images', turn: 910, text: 'Mars diagram', choices: [] },
                { kind: 'notes', turn: 1200, text: 'Atmosphere', choices: ['Mars has a thin atmosphere', 'Unspoken point'] }
            ],
            layout: {
                type: 'Stack',
                children: [
                    {
                        type: 'Columns',
                        children: [
                            { type: 'ImageGallery', children: [] },
                            { type: 'Quiz', children: [] }
                        ]
                    },
                    { type: 'Notes', children: [] }
                ]
            }
        },
        [question, diagram, notes]
    )!
    const spec = buildDisplaySpec(presentation)!
    expect(spec.elements['display-0']).toMatchObject({ type: 'Columns', children: ['display-0-0', 'display-0-1'] })
    expect(spec.elements['display-0-0']?.type).toBe('ImageGallery')
    expect(spec.elements['display-0-1']?.props).not.toHaveProperty('answer')
    expect(spec.elements['display-1']?.props).toEqual({ title: 'Atmosphere', points: ['Mars has a thin atmosphere'] })

    const moved = applyDisplayPlan(
        presentation,
        {
            updates: [],
            layout: {
                type: 'Columns',
                children: [
                    { type: 'Quiz', children: [] },
                    { type: 'Notes', children: [] }
                ]
            }
        },
        []
    )!
    expect(moved.panels).toEqual(presentation.panels)
    expect(Object.values(buildDisplaySpec(moved)!.elements).map(({ type }) => type)).toEqual(['Quiz', 'Notes', 'Columns'])

    const clear: Caption = { speaker: 'user', start: 1600, end: 1900, text: 'Hide the diagram.' }
    const cleared = applyDisplayPlan(presentation, { updates: [{ kind: 'clear', turn: 1600, text: 'ImageGallery', choices: [] }], layout: null }, [clear])!
    expect(Object.values(buildDisplaySpec(cleared)!.elements).map(({ type }) => type)).toEqual(['Quiz', 'Notes', 'Stack'])
})

test('image results require a safe HTTPS asset and a source', () => {
    const item = {
        type: 'image_result',
        image_url: 'https://images.example.org/saturn.jpg',
        source_website_url: 'https://example.org/saturn',
        caption: ' Saturn '
    }
    const output = [
        {
            type: 'web_search_call',
            status: 'completed',
            results: [{ ...item, image_url: 'https://127.0.0.1/saturn.jpg' }, { ...item, source_website_url: 'javascript:alert(1)' }, item, item]
        }
    ]
    expect(readVisualReferences(output, 'Saturn')).toEqual([{ url: item.image_url, source: item.source_website_url, caption: 'Saturn' }])
})

test('image lookup retries once when the first search returns no images', async () => {
    const item = { type: 'image_result', image_url: 'https://example.org/heart.png', source_website_url: 'https://example.org/heart' }
    const fetch = spyOn(globalThis, 'fetch')
        .mockResolvedValueOnce(Response.json({ output: [] }))
        .mockResolvedValueOnce(Response.json({ output: [{ type: 'web_search_call', status: 'completed', results: [item] }] }))
    try {
        expect(await findVisualReferences('fixture', 'Heart diagram', new AbortController().signal)).toEqual([
            { url: item.image_url, source: item.source_website_url, caption: 'Heart diagram' }
        ])
        expect(fetch).toHaveBeenCalledTimes(2)
    } finally {
        fetch.mockRestore()
    }
})
