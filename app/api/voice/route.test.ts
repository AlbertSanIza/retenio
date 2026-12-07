import { expect, spyOn, test } from 'bun:test'
import { POST } from './route'

test('configures voice hang-up for a standard session offer', async () => {
    const fetch = spyOn(globalThis, 'fetch').mockResolvedValue(Response.json({ transport: { sdp: 'answer' } }))
    try {
        const response = await POST(
            new Request('https://example.test/api/voice', {
                method: 'POST',
                body: JSON.stringify({ sdp: 'v=0\r\nm=audio 9 UDP/TLS/RTP/SAVPF 111', voice: 'marin' })
            })
        )
        expect(response.status).toBe(201)
        expect(fetch).toHaveBeenCalledTimes(1)
        const request = fetch.mock.calls[0][1]
        expect(typeof request?.body).toBe('string')
        const { session } = JSON.parse(String(request?.body))
        expect(session.instructions).toBe((await Bun.file(new URL('./prompts/conversation.md', import.meta.url)).text()).trim())
        expect(session.delegation.responses.instructions).toBe((await Bun.file(new URL('./prompts/delegation.md', import.meta.url)).text()).trim())
        expect(session.delegation.responses.tools.map((tool: { type: string }) => tool.type)).toEqual(['web_search', 'mcp', 'function'])
        expect(session.delegation.responses.tools[2].name).toBe('end_call')
        expect(session.delegation.acknowledgement_delay_ms).toBeUndefined()
        expect(session.client.data_channel.allowed_client_events).toEqual(['session.close', 'response.item.create'])
    } finally {
        fetch.mockRestore()
    }
})
