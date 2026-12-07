import { api } from '@/convex/_generated/api'
import { tokenPattern } from '@/lib/companion/protocol'
import { companionBackend, readCallTicket } from '@/lib/companion/server'
import { ConvexError } from 'convex/values'
import { z } from 'zod'

const theme = z.enum(['evergreen', 'midnight', 'plum'])
const version = z.number().int().nonnegative()
const instruction = z.discriminatedUnion('type', [
    z.object({ type: z.literal('pair'), pairingToken: z.string().regex(tokenPattern), theme, version }),
    z.object({ type: z.literal('theme'), theme, version }),
    z.object({ type: z.literal('disconnect') }),
    z.object({ type: z.literal('call'), ticket: z.string().max(512), ended: z.boolean() })
])

export async function POST(request: Request) {
    const deviceToken = request.headers.get('authorization')?.match(/^Bearer ([a-f0-9]{64})$/)?.[1]
    if (!deviceToken) return Response.json({ error: 'Unauthorized.' }, { status: 401 })

    const input = instruction.safeParse(await request.json().catch(() => null))
    if (!input.success) return Response.json({ error: 'Invalid companion request.' }, { status: 400 })

    const backend = companionBackend()
    if (!backend) return Response.json({ error: 'The web companion is unavailable.' }, { status: 503 })
    const { convex, secret } = backend

    try {
        const message = input.data
        switch (message.type) {
            case 'pair':
                await convex.mutation(api.companion.pairScreen, {
                    deviceToken,
                    pairingToken: message.pairingToken,
                    theme: message.theme,
                    version: message.version
                })
                return Response.json({ paired: true })
            case 'theme': {
                const paired = await convex.mutation(api.companion.syncTheme, { deviceToken, theme: message.theme, version: message.version })
                return Response.json({ paired })
            }
            case 'disconnect':
                await convex.mutation(api.companion.unpairDevice, { deviceToken })
                return Response.json({ paired: false })
            case 'call': {
                if (!secret) return Response.json({ error: 'Live captions are unavailable.' }, { status: 503 })
                const call = readCallTicket(secret, deviceToken, message.ticket)
                if (!call) return Response.json({ error: 'Invalid call ticket.' }, { status: 403 })
                await convex.mutation(api.companion.markCall, { secret, deviceToken, ...call, ended: message.ended })
                return new Response(null, { status: 204 })
            }
        }
    } catch (error) {
        if (error instanceof ConvexError && input.data.type === 'pair') {
            return Response.json({ error: 'This code expired. Get a new code on the web.' }, { status: 409 })
        }
        return Response.json({ error: 'The web companion is unavailable. Try again.' }, { status: 503 })
    }
}
