import { openai } from '@ai-sdk/openai'

const voices = new Set(['marin', 'cedar', 'coral', 'sage', 'ash', 'ballad', 'echo', 'shimmer', 'verse', 'alloy'])

export async function POST(request: Request) {
    if (!process.env.OPENAI_API_KEY) return Response.json({ error: 'Voice backend is not configured.' }, { status: 503 })

    const { sdp, voice } = (await request.json().catch(() => null)) ?? {}
    if (typeof sdp !== 'string' || !sdp.startsWith('v=0') || sdp.length > 64_000 || !voices.has(voice)) {
        return Response.json({ error: 'A valid SDP offer and supported voice are required.' }, { status: 400 })
    }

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
