import type { Caption } from './protocol'

export type VisualReference = { url: string; source: string; caption: string }

export const panelTypes = ['Quiz', 'Options', 'ImageGallery', 'Notes'] as const
export const layoutTypes = ['Stack', 'Columns', ...panelTypes] as const
type PanelType = (typeof panelTypes)[number]

export type DisplayLayout = { type: (typeof layoutTypes)[number]; children: DisplayLayout[] }

type Panels = {
    Quiz?: { question: string; choices: string[]; questionEnd: number; hint?: string; answer?: string }
    Options?: { title: string; choices: string[] }
    ImageGallery?: { title: string; requestedAt: number; images?: VisualReference[] }
    Notes?: { title: string; points: string[] }
}

export type Presentation = { through: number; panels: Panels; layout: DisplayLayout | null }
export type DisplayUpdate = {
    kind: 'quiz' | 'choices' | 'hint' | 'answer' | 'options' | 'images' | 'notes' | 'clear'
    turn: number
    text: string
    choices: string[]
}
export type DisplayPlan = { updates: DisplayUpdate[]; layout: DisplayLayout | null }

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

function applyUpdate(panels: Panels, update: DisplayUpdate, turns: Caption[], through: number) {
    const { kind } = update
    const fromCaller = kind === 'images' || kind === 'clear'
    const turn = turns.find(({ start, speaker }) => start === update.turn && speaker === (fromCaller ? 'user' : 'retenio'))
    if (!turn || turn.end <= through) {
        return
    }
    const text = update.text.trim()
    const quiz = panels.Quiz
    const relatedTurns =
        kind === 'quiz' ? turns.filter((entry) => entry.speaker === 'retenio' && entry.start >= turn.start && entry.start <= turn.end + 4000) : [turn]
    const choices = [...new Set(update.choices.map((choice) => choice.trim()))]
        .filter((choice) => choice.length <= 240 && relatedTurns.some((entry) => wasSpoken(choice, entry)))
        .slice(0, 6)

    let show: PanelType | undefined
    switch (kind) {
        case 'clear': {
            const matches = panelTypes.filter((type) => panels[type] && (text === 'all' || text === type))
            if (!matches.length) {
                return
            }
            for (const type of matches) {
                delete panels[type]
            }
            break
        }
        case 'images':
            if (!text || text.length > 160) {
                return
            }
            if (panels.ImageGallery?.images?.length === 0 || !panels.ImageGallery || normalized(panels.ImageGallery.title) !== normalized(text)) {
                panels.ImageGallery = { title: text, requestedAt: turn.end }
            }
            show = 'ImageGallery'
            break
        case 'quiz':
            if (text.length > 400 || !text.normalize('NFKC').endsWith('?') || !turn.text.normalize('NFKC').includes('?') || !wasSpoken(text, turn)) {
                return
            }
            if (quiz && normalized(quiz.question) === normalized(text)) {
                if (!quiz.answer && choices.length > quiz.choices.length) {
                    panels.Quiz = { ...quiz, choices, questionEnd: turn.end }
                }
            } else {
                panels.Quiz = { question: text, choices, questionEnd: turn.end }
            }
            show = 'Quiz'
            break
        case 'choices':
            if (!quiz || quiz.answer || choices.length <= quiz.choices.length) {
                return
            }
            panels.Quiz = { ...quiz, choices, questionEnd: turn.end }
            show = 'Quiz'
            break
        case 'hint':
        case 'answer': {
            if (!quiz || quiz.answer || text.length > 520 || !wasSpoken(text, turn)) {
                return
            }
            const reply = turns.findLast((entry) => entry.speaker === 'user' && entry.end >= quiz.questionEnd && entry.start < turn.start)
            if (!reply) {
                return
            }
            panels.Quiz = { ...quiz, [kind]: text }
            show = 'Quiz'
            break
        }
        case 'options':
            if (choices.length < 2 || text.length > 100) {
                return
            }
            panels.Options = { title: text || 'Options', choices }
            show = 'Options'
            break
        case 'notes':
            if (!choices.length || text.length > 100) {
                return
            }
            panels.Notes = { title: text || 'Key points', points: choices }
            show = 'Notes'
            break
    }

    return { through: turn.end, show }
}

function availableLayout(layout: DisplayLayout | null, panels: Panels, seen: Set<PanelType>): DisplayLayout | null {
    if (!layout) {
        return null
    }
    const { type } = layout
    if (type === 'Stack' || type === 'Columns') {
        const children = layout.children.flatMap((child) => availableLayout(child, panels, seen) ?? [])
        return children.length > 1 ? { type, children } : (children[0] ?? null)
    }
    if (!panels[type] || seen.has(type)) {
        return null
    }
    seen.add(type)
    return { type, children: [] }
}

export function applyDisplayPlan(current: Presentation | undefined, plan: DisplayPlan, turns: Caption[]): Presentation | undefined {
    const panels = { ...current?.panels }
    const originalThrough = current?.through ?? -1
    let through = originalThrough
    const requested = new Set<PanelType>()
    for (const update of [...plan.updates].sort((a, b) => a.turn - b.turn)) {
        const result = applyUpdate(panels, update, turns, originalThrough)
        if (result) {
            through = Math.max(through, result.through)
            if (result.show) {
                requested.add(result.show)
            }
        }
    }

    const seen = new Set<PanelType>()
    const existingLayout = current?.layout ?? null
    const chosen = availableLayout(plan.layout ?? existingLayout, panels, seen)
    const extra = [...requested].filter((type) => panels[type] && !seen.has(type)).map((type) => ({ type, children: [] }))
    const children = chosen ? [chosen, ...extra] : extra
    const layout: DisplayLayout | null = children.length > 1 ? { type: 'Stack', children } : (children[0] ?? null)
    if (through === originalThrough && JSON.stringify(layout) === JSON.stringify(existingLayout)) {
        return
    }
    return { through, panels, layout }
}
