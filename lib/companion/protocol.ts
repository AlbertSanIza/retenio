export const tokenPattern = /^[a-f0-9]{64}$/
export const sessionPattern = /^[A-Za-z0-9_-]{1,256}$/
export const callLifetime = 2 * 60 * 60_000 + 60_000

export type Caption = {
    speaker: 'user' | 'retenio'
    start: number
    end: number
    text: string
}

export type Fragment = { id: string; caption: Caption }

export function retainFragments(current: Fragment[], incoming: Fragment[]) {
    const fragments = [...current]
    const ids = new Set(current.map(({ id }) => id))
    for (const { id, caption } of incoming) {
        if (ids.has(id)) {
            continue
        }
        ids.add(id)
        fragments.push({ id, caption: { ...caption, text: caption.text.slice(0, 256) } })
    }
    return fragments.slice(-320)
}

export function captionTurns(fragments: Fragment[]) {
    const turns: Caption[] = []
    const latest: Partial<Record<Caption['speaker'], Caption>> = {}
    const ordered = fragments.map(({ caption }) => caption).sort((a, b) => a.start - b.start)
    for (const caption of ordered) {
        const last = latest[caption.speaker]
        const other = latest[caption.speaker === 'user' ? 'retenio' : 'user']
        // Full-duplex transcripts can interleave while both people finish speaking.
        // A reply starts a new turn, but overlapping fragments stay with their speaker.
        const replied =
            last &&
            other &&
            other.start >= last.start &&
            other.end <= caption.start &&
            (other.start >= last.end || caption.start - last.end > 500) &&
            /[\p{L}\p{N}]/u.test(other.text)
        if (last && !replied && caption.start <= last.end + 1400) {
            last.text = (last.text + caption.text).slice(-3000)
            last.end = Math.max(last.end, caption.end)
        } else {
            latest[caption.speaker] = { ...caption }
            turns.push(latest[caption.speaker]!)
        }
    }
    return turns.slice(-30)
}

type LiveEvent = {
    type?: unknown
    event_id?: unknown
    delta?: unknown
    start_ms?: unknown
    end_ms?: unknown
}

export function readCaption(event: LiveEvent): Fragment | undefined {
    const speaker = event.type === 'session.input_transcript.delta' ? 'user' : event.type === 'session.output_transcript.delta' ? 'retenio' : null
    const { event_id: id, delta: text, start_ms: start, end_ms: end } = event
    if (speaker && typeof id === 'string' && typeof text === 'string' && typeof start === 'number' && typeof end === 'number') {
        return { id, caption: { speaker, start, end, text } }
    }
}
