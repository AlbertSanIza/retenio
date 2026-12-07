export const pairingPrefix = 'retenio:companion:'
export const tokenPattern = /^[a-f0-9]{64}$/
export const sessionPattern = /^[A-Za-z0-9_-]{1,256}$/
export const pairingLifetime = 5 * 60_000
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
        if (ids.has(id)) continue
        ids.add(id)
        fragments.push({ id, caption: { ...caption, text: caption.text.slice(0, 256) } })
    }
    return fragments.slice(-320)
}

export function captionTurns(fragments: Fragment[]) {
    const turns: Caption[] = []
    const ordered = fragments.map(({ caption }) => caption).sort((a, b) => a.start - b.start)
    for (const caption of ordered) {
        const last = turns.at(-1)
        if (last?.speaker === caption.speaker && caption.start <= last.end + 1400) {
            last.text = (last.text + caption.text).slice(-3000)
            last.end = Math.max(last.end, caption.end)
        } else {
            turns.push({ ...caption })
        }
    }
    return turns.slice(-30)
}
