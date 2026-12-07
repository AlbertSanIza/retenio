import { describe, expect, test } from 'bun:test'
import { callLifetime, captionTurns, retainFragments, type Fragment } from './protocol'
import { issueCallTicket, readCallTicket } from './server'

describe('sideband captions', () => {
    test('keeps each speaker’s overlapping fragments together without merging an actual reply', () => {
        const fragments: Fragment[] = [
            { id: '1', caption: { speaker: 'user', start: 0, end: 1400, text: 'Please give me a' } },
            { id: '2', caption: { speaker: 'retenio', start: 1500, end: 1700, text: 'Think' } },
            { id: '3', caption: { speaker: 'user', start: 1600, end: 1800, text: ' hint.' } },
            { id: '4', caption: { speaker: 'retenio', start: 1700, end: 2500, text: ' about its color.' } },
            { id: '5', caption: { speaker: 'user', start: 3000, end: 3600, text: 'Tell me.' } },
            { id: '6', caption: { speaker: 'retenio', start: 3750, end: 4100, text: 'It is Mars.' } }
        ]
        expect(captionTurns(fragments).map(({ text }) => text)).toEqual(['Please give me a hint.', 'Think about its color.', 'Tell me.', 'It is Mars.'])
    })

    test('deduplicates replayed events and preserves timing across speakers', () => {
        const first: Fragment = { id: 'a', caption: { speaker: 'retenio', start: 200, end: 300, text: 'H' } }
        const second: Fragment = { id: 'b', caption: { speaker: 'retenio', start: 300, end: 400, text: 'ello' } }
        const user: Fragment = { id: 'c', caption: { speaker: 'user', start: 0, end: 150, text: 'Hi' } }
        const fragments = retainFragments([first, second], [first, user, second])

        expect(captionTurns(fragments)).toEqual([
            { speaker: 'user', start: 0, end: 150, text: 'Hi' },
            { speaker: 'retenio', start: 200, end: 400, text: 'Hello' }
        ])
    })
})

describe('companion call tickets', () => {
    test('binds an opaque Live ID to a device and rejects expired or tampered tickets', () => {
        const previous = process.env.RETENIO_COMPANION_SECRET
        const secret = 'a'.repeat(64)
        const device = 'b'.repeat(64)
        process.env.RETENIO_COMPANION_SECRET = secret
        try {
            const now = Date.now()
            const ticket = issueCallTicket(device, 'live_test', now)!
            const expired = issueCallTicket(device, 'sess_old', now - callLifetime)!
            expect(readCallTicket(secret, device, ticket)).toEqual({ sessionId: 'live_test', issuedAt: now })
            expect(readCallTicket(secret, 'c'.repeat(64), ticket)).toBeUndefined()
            expect(readCallTicket(secret, device, 'a' + ticket.slice(1))).toBeUndefined()
            expect(readCallTicket(secret, device, expired)).toBeUndefined()
        } finally {
            if (previous === undefined) {
                delete process.env.RETENIO_COMPANION_SECRET
            } else {
                process.env.RETENIO_COMPANION_SECRET = previous
            }
        }
    })
})
