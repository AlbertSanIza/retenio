import type { Caption } from './protocol'

export type VisualReference = { url: string; source: string; caption: string }
export type StudyCard =
    | { kind: 'quiz'; question: string; choices: string[]; questionEnd: number; hint?: string; answer?: string }
    | { kind: 'options'; title: string; choices: string[] }
    | { kind: 'images'; title: string; images?: VisualReference[] }

export type Presentation = { through: number; card: StudyCard | null }
export type DisplayAction = {
    kind: 'none' | 'quiz' | 'choices' | 'hint' | 'answer' | 'options' | 'images' | 'clear'
    turn: number
    text: string
    choices: string[]
}

function normalized(text: string) {
    return text
        .normalize('NFKC')
        .toLowerCase()
        .replace(/[^\p{L}\p{N}]+/gu, ' ')
        .trim()
}

function wasSpoken(text: string, turn: Caption) {
    const phrase = normalized(text)
    return phrase.length > 0 && ` ${normalized(turn.text)} `.includes(` ${phrase} `)
}

export function applyDisplayAction(current: Presentation | undefined, action: DisplayAction, turns: Caption[]): Presentation | undefined {
    if (action.kind === 'none') {
        return
    }
    const requester = action.kind === 'images' || action.kind === 'clear'
    const turn = turns.find(({ start, speaker }) => start === action.turn && speaker === (requester ? 'user' : 'retenio'))
    if (!turn || turn.end <= (current?.through ?? -1)) {
        return
    }
    const text = action.text.trim()
    const through = turn.end
    const previous = current?.card
    const spokenChoices = action.choices.map((choice) => choice.trim())
    const relatedTurns =
        action.kind === 'quiz' ? turns.filter((entry) => entry.speaker === 'retenio' && entry.start >= turn.start && entry.start <= turn.end + 4000) : [turn]
    const choices = [...new Set(spokenChoices)].filter((choice) => choice.length <= 240 && relatedTurns.some((entry) => wasSpoken(choice, entry))).slice(0, 6)

    switch (action.kind) {
        case 'clear':
            return { through, card: null }
        case 'images':
            if (!text || text.length > 160) {
                return
            }
            if (previous?.kind === 'images' && previous.images?.length !== 0 && normalized(previous.title) === normalized(text)) {
                return
            }
            return { through, card: { kind: 'images', title: text } }
        case 'quiz':
            if (text.length > 400 || !text.normalize('NFKC').endsWith('?') || !turn.text.normalize('NFKC').includes('?') || !wasSpoken(text, turn)) {
                return
            }
            if (previous?.kind === 'quiz' && normalized(previous.question) === normalized(text)) {
                if (choices.length <= previous.choices.length) {
                    return
                }
                return { through, card: { ...previous, choices, questionEnd: through } }
            }
            return { through, card: { kind: 'quiz', question: text, choices, questionEnd: through } }
        case 'choices':
            if (previous?.kind !== 'quiz' || previous.answer || choices.length <= previous.choices.length) {
                return
            }
            return { through, card: { ...previous, choices, questionEnd: through } }
        case 'hint':
        case 'answer': {
            if (previous?.kind !== 'quiz' || previous.answer || text.length > 520 || !wasSpoken(text, turn)) {
                return
            }
            const reply = turns.findLast((entry) => entry.speaker === 'user' && entry.end >= previous.questionEnd && entry.start < turn.start)
            if (!reply) {
                return
            }
            return { through, card: { ...previous, [action.kind]: text } }
        }
        case 'options':
            if (choices.length < 2 || text.length > 100) {
                return
            }
            return { through, card: { kind: 'options', title: text, choices } }
    }
}
