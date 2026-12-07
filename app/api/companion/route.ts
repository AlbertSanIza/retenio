import { api } from '@/convex/_generated/api'
import { buildDisplaySpec } from '@/lib/companion/display-spec'
import { Presenter } from '@/lib/companion/presenter'
import { readCaption } from '@/lib/companion/protocol'
import { companionBackend, readCallTicket } from '@/lib/companion/server'
import { readSources } from '@/lib/companion/sources'
import { ConvexClient } from 'convex/browser'
import type { NextRequest } from 'next/server'
import WebSocket from 'ws'
import { z } from 'zod'

export const maxDuration = 300

const instruction = z.object({ ticket: z.string().max(512), ended: z.boolean() })

export async function POST(request: Request) {
    const deviceToken = request.headers.get('authorization')?.match(/^Bearer ([a-f0-9]{64})$/)?.[1]
    if (!deviceToken) {
        return Response.json({ error: 'Unauthorized.' }, { status: 401 })
    }
    const input = instruction.safeParse(await request.json().catch(() => null))
    if (!input.success) {
        return Response.json({ error: 'Invalid companion request.' }, { status: 400 })
    }

    const backend = companionBackend()
    if (!backend?.secret) {
        return Response.json({ error: 'Live captions are unavailable.' }, { status: 503 })
    }
    const { convex, secret } = backend
    const call = readCallTicket(secret, deviceToken, input.data.ticket)
    if (!call) {
        return Response.json({ error: 'Invalid call ticket.' }, { status: 403 })
    }
    try {
        await convex.mutation(api.companion.markCall, { secret, deviceToken, ...call, ended: input.data.ended })
        return new Response(null, { status: 204 })
    } catch {
        return Response.json({ error: 'The web companion is unavailable.' }, { status: 503 })
    }
}

export async function GET(request: NextRequest) {
    const screenId = request.cookies.get('retenio.companion.screenId')?.value
    const backend = companionBackend()
    const apiKey = process.env.OPENAI_API_KEY
    if (!screenId || !backend?.secret || !apiKey) {
        return new Response(null, { status: 404 })
    }

    const { convex, secret } = backend
    const args = { screenId, secret }
    const call = await convex.query(api.companion.streamCall, args).catch(() => null)
    if (!call || String(call.startedAt) !== request.nextUrl.searchParams.get('call')) {
        return new Response(null, { status: 404 })
    }

    const encoder = new TextEncoder()
    const client = new ConvexClient(process.env.NEXT_PUBLIC_CONVEX_URL!)
    const socket = new WebSocket(`wss://api.openai.com/v1/live/sessions/${encodeURIComponent(call.sessionId)}/attach`, {
        headers: { Authorization: `Bearer ${apiKey}` },
        handshakeTimeout: 10_000
    })
    let stop: () => void
    const stream = new ReadableStream<Uint8Array>({
        start(controller) {
            let stopped = false
            const write = (text: string) => {
                if (!stopped) {
                    controller.enqueue(encoder.encode(text))
                }
            }
            const publish = (data: unknown) => write(`data: ${JSON.stringify(data)}\n\n`)
            const presenter = new Presenter(apiKey, (presentation) => publish({ display: buildDisplaySpec(presentation) }))
            const heartbeat = setInterval(() => write(': heartbeat\n\n'), 20_000)
            const unsubscribe = client.onUpdate(
                api.companion.streamCall,
                args,
                (current) => {
                    if (current?.sessionId !== call.sessionId) {
                        finish()
                    }
                },
                close
            )

            stop = () => {
                if (stopped) {
                    return
                }
                stopped = true
                request.signal.removeEventListener('abort', close)
                unsubscribe()
                void client.close()
                socket.terminate()
                presenter.stop()
                clearInterval(heartbeat)
            }
            function close() {
                if (!stopped) {
                    stop()
                    controller.close()
                }
            }
            function finish() {
                write('event: ended\ndata: {}\n\n')
                close()
            }
            socket.on('error', close)
            socket.on('close', close)
            socket.on('unexpected-response', (_request, response) => {
                response.resume()
                if (response.statusCode === 404 || response.statusCode === 409) {
                    finish()
                } else {
                    close()
                }
            })
            socket.on('message', (data) => {
                const event = JSON.parse(data.toString())
                if (event.type === 'session.closed') {
                    finish()
                    return
                }
                const fragment = readCaption(event)
                if (fragment) {
                    publish({ fragment })
                    presenter.receive(fragment)
                }
                if (event.type === 'response.event') {
                    const sources = readSources(event)
                    if (sources.length) {
                        publish({ sources })
                    }
                }
            })

            presenter.restore(null)
            write('retry: 1000\n\n')
            request.signal.addEventListener('abort', close, { once: true })
            if (request.signal.aborted) {
                close()
            }
        },
        cancel() {
            stop()
        }
    })
    return new Response(stream, {
        headers: {
            'Content-Type': 'text/event-stream',
            'Cache-Control': 'no-cache, no-transform'
        }
    })
}
