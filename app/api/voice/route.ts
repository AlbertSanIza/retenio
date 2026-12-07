import { tokenPattern } from '@/lib/companion/protocol'
import { issueCallTicket } from '@/lib/companion/server'
import { readFileSync } from 'node:fs'
import { join } from 'node:path'
import { z } from 'zod'

const offerSchema = z.object({
    sdp: z
        .string()
        .max(65_536)
        .regex(/^v=0\r?\n/)
        .regex(/^m=audio \d+ /m),
    voice: z.enum(['alloy', 'ash', 'ballad', 'cedar', 'coral', 'echo', 'marin', 'sage', 'shimmer', 'verse']),
    deviceToken: z.string().regex(tokenPattern).optional()
})

const liveInstructions = readFileSync(join(process.cwd(), 'app/api/voice/prompts/conversation.md'), 'utf8').trim()

const backendInstructions = readFileSync(join(process.cwd(), 'app/api/voice/prompts/delegation.md'), 'utf8').trim()

export async function POST(request: Request) {
    const offer = offerSchema.safeParse(await request.json().catch(() => null))
    if (!offer.success) {
        return Response.json({ error: 'Invalid Request' }, { status: 400 })
    }
    try {
        const { sdp, voice, deviceToken } = offer.data
        const issuedAt = Date.now()
        const response = await fetch('https://api.openai.com/v1/live/sessions', {
            method: 'POST',
            signal: AbortSignal.any([request.signal, AbortSignal.timeout(15_000)]),
            headers: { Authorization: `Bearer ${process.env.OPENAI_API_KEY}`, 'Content-Type': 'application/json' },
            body: JSON.stringify({
                transport: { type: 'webrtc', sdp },
                session: {
                    model: 'gpt-live-1.1',
                    audio: { output: { voice } },
                    client: { data_channel: { allowed_client_events: ['session.close', 'response.item.create'] } },
                    instructions: liveInstructions,
                    input: [
                        {
                            type: 'message',
                            role: 'developer',
                            content: [{ type: 'input_text', text: 'Greet the caller now in one short, friendly sentence in English. Then pause and listen.' }]
                        }
                    ],
                    delegation: {
                        type: 'responses',
                        responses: {
                            model: 'gpt-6.2-sol',
                            reasoning: { effort: 'low' },
                            instructions: backendInstructions,
                            tools: [
                                { type: 'web_search' },
                                {
                                    type: 'mcp',
                                    server_label: 'openai_docs',
                                    server_description: 'Search public OpenAI developer documentation.',
                                    server_url: 'https://developers.openai.com/mcp',
                                    allowed_tools: ['search_openai_docs'],
                                    require_approval: 'never'
                                },
                                {
                                    type: 'function',
                                    name: 'end_call',
                                    description: 'End the call after the voice model’s farewell has finished playing.',
                                    strict: true,
                                    parameters: { type: 'object', properties: {}, required: [], additionalProperties: false }
                                }
                            ]
                        }
                    }
                }
            })
        })
        if (response.ok) {
            const result = await response.json()
            const answer = result.transport?.sdp
            if (typeof answer === 'string' && answer) {
                const companionTicket = deviceToken && issueCallTicket(deviceToken, result.session?.id, issuedAt)
                return Response.json({ sdp: answer, companionTicket }, { status: 201 })
            }
        }
    } catch {
        // Network failures and rejected sessions use the same response.
    }
    return Response.json({ error: 'Failed to start session!' }, { status: 502 })
}
