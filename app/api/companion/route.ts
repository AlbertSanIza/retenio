import { api } from '@/convex/_generated/api'
import { companionBackend, readCallTicket } from '@/lib/companion/server'
import { z } from 'zod'

const instruction = z.object({ ticket: z.string().max(512), ended: z.boolean() })

export async function POST(request: Request) {
    const deviceToken = request.headers.get('authorization')?.match(/^Bearer ([a-f0-9]{64})$/)?.[1]
    if (!deviceToken) {
        return Response.json({ error: 'Unauthorized.' }, { status: 401 })
    }
    const input = instruction.safeParse(await request.json().catch(() => null))
    if (!input.success) {
        return Response.json({ error: 'Invalid companion request.' }, { status: 400 })
    }

    const backend = companionBackend()
    if (!backend?.secret) {
        return Response.json({ error: 'Live captions are unavailable.' }, { status: 503 })
    }
    const { convex, secret } = backend
    const call = readCallTicket(secret, deviceToken, input.data.ticket)
    if (!call) {
        return Response.json({ error: 'Invalid call ticket.' }, { status: 403 })
    }
    try {
        await convex.mutation(api.companion.markCall, { secret, deviceToken, ...call, ended: input.data.ended })
        return new Response(null, { status: 204 })
    } catch {
        return Response.json({ error: 'The web companion is unavailable.' }, { status: 503 })
    }
}
