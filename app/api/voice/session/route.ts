import { timingSafeEqual } from 'node:crypto'

const supportedVoices = new Set(['marin', 'cedar', 'coral', 'sage', 'ash', 'ballad', 'echo', 'shimmer', 'verse', 'alloy'])

export async function POST(request: Request) {
    const apiKey = process.env.OPENAI_API_KEY
    const accessToken = process.env.RETENIO_VOICE_ACCESS_TOKEN
    if (!apiKey || !accessToken) {
        return Response.json({ error: 'Voice backend is not configured.' }, { status: 503 })
    }

    const actual = Buffer.from(request.headers.get('authorization') ?? '')
    const expected = Buffer.from(`Bearer ${accessToken}`)
    if (actual.length !== expected.length || !timingSafeEqual(actual, expected)) {
        return Response.json({ error: 'Voice backend access was denied.' }, { status: 401 })
    }

    const body = await request.json().catch(() => null)
    if (typeof body?.sdp !== 'string' || !body.sdp.startsWith('v=0') || body.sdp.length > 64_000 || !supportedVoices.has(body.voice)) {
        return Response.json({ error: 'A valid SDP offer and supported voice are required.' }, { status: 400 })
    }

    try {
        const upstream = await fetch('https://api.openai.com/v1/live/sessions', {
            method: 'POST',
            headers: { Authorization: `Bearer ${apiKey}`, 'Content-Type': 'application/json' },
            signal: AbortSignal.any([request.signal, AbortSignal.timeout(15_000)]),
            body: JSON.stringify({
                session: {
                    model: 'gpt-live-1.1',
                    instructions: 'You are Retenio, a friendly AI conversation partner. Keep replies concise and conversational.',
                    audio: { output: { voice: body.voice } }
                },
                transport: { type: 'webrtc', sdp: body.sdp }
            })
        })
        if (!upstream.ok) {
            console.error('GPT Live session creation failed', upstream.status, upstream.headers.get('x-request-id'))
            return Response.json({ error: 'GPT Live could not start a session.' }, { status: 502 })
        }

        const result = await upstream.json()
        if (typeof result.transport?.sdp !== 'string' || !result.transport.sdp) {
            return Response.json({ error: 'GPT Live returned no SDP answer.' }, { status: 502 })
        }
        return Response.json({ sdp: result.transport.sdp }, { status: 201 })
    } catch {
        return Response.json({ error: 'Could not reach GPT Live.' }, { status: 502 })
    }
}
