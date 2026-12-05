import { openai } from '@ai-sdk/openai'
import { z } from 'zod'

const offer = z.object({
    sdp: z
        .string()
        .max(65_536)
        .regex(/^v=0\r?\n/)
        .regex(/^m=audio \d+ /m),
    voice: z.enum(['alloy', 'ash', 'ballad', 'cedar', 'coral', 'echo', 'marin', 'sage', 'shimmer', 'verse'])
})

export async function POST(request: Request) {
    const result = offer.safeParse(await request.json().catch(() => null))
    if (!result.success) {
        return Response.json({ error: 'A WebRTC audio offer and a supported voice are required.' }, { status: 400 })
    }
    const { sdp, voice } = result.data
    try {
        const answer = await openai.experimental_realtime('gpt-live-1.1', { api: 'live' }).doCreateWebRTCSession({
            sdp,
            sessionConfig: {
                instructions: 'You are Retenio, a friendly AI conversation partner. Keep replies concise and conversational.',
                voice
            },
            abortSignal: AbortSignal.any([request.signal, AbortSignal.timeout(15_000)])
        })
        return Response.json({ sdp: answer.sdp }, { status: 201 })
    } catch {
        return Response.json({ error: 'GPT Live could not start a session.' }, { status: 502 })
    }
}
