import { api } from '@/convex/_generated/api'
import { THEME } from '@/convex/schema'
import { ConvexHttpClient } from 'convex/browser'
import { z } from 'zod'

const theme = z.enum(THEME.members.map((member) => member.value))
const instruction = z.discriminatedUnion('type', [
    z.object({ type: z.literal('pair'), screenId: z.string().regex(/^[a-f0-9]{64}$/), theme }),
    z.object({ type: z.literal('theme'), theme }),
    z.object({ type: z.literal('disconnect') })
])

export async function POST(request: Request) {
    const deviceId = request.headers.get('authorization')?.match(/^Bearer ([a-f0-9]{64})$/)?.[1]
    if (!deviceId) {
        return Response.json({ error: 'Unauthorized.' }, { status: 401 })
    }

    const input = instruction.safeParse(await request.json().catch(() => null))
    if (!input.success) {
        return Response.json({ error: 'Invalid companion request.' }, { status: 400 })
    }

    const url = process.env.NEXT_PUBLIC_CONVEX_URL
    if (!url) {
        return Response.json({ error: 'The web companion is unavailable.' }, { status: 503 })
    }

    try {
        const convex = new ConvexHttpClient(url)
        const message = input.data
        switch (message.type) {
            case 'pair':
                await convex.mutation(api.session.pair, {
                    deviceId,
                    screenId: message.screenId,
                    theme: message.theme
                })
                return Response.json({ paired: true })
            case 'theme': {
                const paired = await convex.mutation(api.update.theme, { deviceId, theme: message.theme })
                return Response.json({ paired })
            }
            case 'disconnect':
                await convex.mutation(api.session.unpair, { deviceId })
                return Response.json({ paired: false })
        }
    } catch {
        return Response.json({ error: 'The web companion is unavailable. Try again.' }, { status: 503 })
    }
}
