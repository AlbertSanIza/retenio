import { openai } from '@ai-sdk/openai'

export async function POST(request: Request) {
    const { sdp, voice } = (await request.json().catch(() => null)) ?? {}
    if (typeof sdp !== 'string' || !sdp || typeof voice !== 'string' || !voice) {
        return Response.json({ error: 'An SDP offer and voice are required.' }, { status: 400 })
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
