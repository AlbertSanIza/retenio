import { openai } from '@ai-sdk/openai'
import { z } from 'zod'

const offerSchema = z.object({
    sdp: z
        .string()
        .max(65_536)
        .regex(/^v=0\r?\n/)
        .regex(/^m=audio \d+ /m),
    voice: z.enum(['alloy', 'ash', 'ballad', 'cedar', 'coral', 'echo', 'marin', 'sage', 'shimmer', 'verse'])
})

export async function POST(request: Request) {
    const offer = offerSchema.safeParse(await request.json().catch(() => null))
    if (!offer.success) {
        return Response.json({ error: 'Invalid Request' }, { status: 400 })
    }
    try {
        const { sdp, voice } = offer.data
        const answer = await openai.experimental_realtime('gpt-live-1.1', { api: 'live' }).doCreateWebRTCSession({
            sdp,
            abortSignal: AbortSignal.any([request.signal, AbortSignal.timeout(15_000)]),
            sessionConfig: {
                voice,
                instructions: 'You are Retenio, a friendly AI conversation partner. Keep replies concise and conversational.',
                providerOptions: {
                    openai: {
                        input: [
                            {
                                type: 'message',
                                role: 'developer',
                                content: [
                                    { type: 'input_text', text: 'Greet the caller now in one short, friendly sentence in English. Then pause and listen.' }
                                ]
                            }
                        ]
                    }
                }
            }
        })
        return Response.json({ sdp: answer.sdp }, { status: 201 })
    } catch {
        return Response.json({ error: 'Failed to start session!' }, { status: 502 })
    }
}
