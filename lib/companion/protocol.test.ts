import { describe, expect, test } from 'bun:test'
import { callLifetime, captionTurns, retainFragments, type Fragment } from './protocol'
import { issueCallTicket, readCallTicket } from './server'

describe('sideband captions', () => {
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
            if (previous === undefined) delete process.env.RETENIO_COMPANION_SECRET
            else process.env.RETENIO_COMPANION_SECRET = previous
        }
    })
})
