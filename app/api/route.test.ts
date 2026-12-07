import { expect, spyOn, test } from 'bun:test'
import { POST } from './route'

test.each([undefined, false, true])('advertises the voice hang-up tool only when the client supports it (%s)', async (supportsVoiceHangup) => {
    const fetch = spyOn(globalThis, 'fetch').mockResolvedValue(Response.json({ transport: { sdp: 'answer' } }))
    try {
        const response = await POST(
            new Request('https://example.test/api', {
                method: 'POST',
                body: JSON.stringify({ sdp: 'v=0\r\nm=audio 9 UDP/TLS/RTP/SAVPF 111', voice: 'marin', supportsVoiceHangup })
            })
        )
        expect(response.status).toBe(201)
        expect(fetch).toHaveBeenCalledTimes(1)
        const request = fetch.mock.calls[0][1]
        expect(typeof request?.body).toBe('string')
        const { session } = JSON.parse(String(request?.body))
        expect(session.delegation.responses.tools.map((tool: { type: string }) => tool.type)).toEqual(
            supportsVoiceHangup ? ['web_search', 'mcp', 'function'] : ['web_search', 'mcp']
        )
        expect(session.client.data_channel.allowed_client_events).toEqual(
            supportsVoiceHangup ? ['session.close', 'response.item.create', 'response.create'] : ['session.close']
        )
        if (supportsVoiceHangup) expect(session.delegation.responses.tools[2].name).toBe('end_call')
    } finally {
        fetch.mockRestore()
    }
})
