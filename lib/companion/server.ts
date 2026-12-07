import { ConvexHttpClient } from 'convex/browser'
import { createHmac, timingSafeEqual } from 'node:crypto'
import { z } from 'zod'
import { callLifetime, sessionPattern, tokenPattern } from './protocol'

const callSchema = z.object({
    sessionId: z.string().regex(sessionPattern),
    issuedAt: z.number().int().positive()
})

function signature(secret: string, deviceToken: string, payload: string) {
    return createHmac('sha256', secret).update(`call:${deviceToken}:${payload}`).digest()
}

export function companionBackend() {
    const url = process.env.NEXT_PUBLIC_CONVEX_URL
    const secret = process.env.RETENIO_COMPANION_SECRET
    if (url) {
        return { convex: new ConvexHttpClient(url), secret: secret && tokenPattern.test(secret) ? secret : undefined }
    }
}

export function issueCallTicket(deviceToken: string, sessionId: unknown, issuedAt: number) {
    const secret = process.env.RETENIO_COMPANION_SECRET
    const call = callSchema.safeParse({ sessionId, issuedAt })
    if (!secret || !tokenPattern.test(secret) || !call.success) {
        return
    }
    const payload = Buffer.from(JSON.stringify(call.data)).toString('base64url')
    return `${payload}.${signature(secret, deviceToken, payload).toString('base64url')}`
}

export function readCallTicket(secret: string, deviceToken: string, ticket: string) {
    const [payload, proof, extra] = ticket.split('.')
    if (!payload || !proof || extra !== undefined || !/^[\w-]{43}$/.test(proof)) {
        return
    }
    const actual = Buffer.from(proof, 'base64url')
    const expected = signature(secret, deviceToken, payload)
    if (actual.length !== expected.length || !timingSafeEqual(actual, expected)) {
        return
    }
    try {
        const call = callSchema.parse(JSON.parse(Buffer.from(payload, 'base64url').toString()))
        const now = Date.now()
        if (call.issuedAt <= now && call.issuedAt + callLifetime > now) {
            return call
        }
    } catch {
        return
    }
}
