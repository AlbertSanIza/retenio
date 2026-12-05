const voices = new Set(['marin', 'cedar', 'coral', 'sage', 'ash', 'ballad', 'echo', 'shimmer', 'verse', 'alloy'])

export async function POST(request: Request) {
    const apiKey = process.env.OPENAI_API_KEY
    if (!apiKey) return Response.json({ error: 'Voice backend is not configured.' }, { status: 503 })

    const { sdp, voice } = (await request.json().catch(() => null)) ?? {}
    if (typeof sdp !== 'string' || !sdp.startsWith('v=0') || sdp.length > 64_000 || !voices.has(voice)) {
        return Response.json({ error: 'A valid SDP offer and supported voice are required.' }, { status: 400 })
    }

    try {
        const response = await fetch('https://api.openai.com/v1/live/sessions', {
            method: 'POST',
            headers: { Authorization: `Bearer ${apiKey}`, 'Content-Type': 'application/json' },
            signal: AbortSignal.any([request.signal, AbortSignal.timeout(15_000)]),
            body: JSON.stringify({
                session: {
                    model: 'gpt-live-1.1',
                    instructions: 'You are Retenio, a friendly AI conversation partner. Keep replies concise and conversational.',
                    audio: { output: { voice } }
                },
                transport: { type: 'webrtc', sdp }
            })
        })
        const result = response.ok ? await response.json() : null
        const answer = result?.transport?.sdp
        if (typeof answer === 'string' && answer) return Response.json({ sdp: answer }, { status: 201 })
    } catch {
        // Network and decoding errors use the same response as a rejected offer.
    }

    return Response.json({ error: 'GPT Live could not start a session.' }, { status: 502 })
}
