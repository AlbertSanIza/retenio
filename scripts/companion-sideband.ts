import { ConvexClient } from 'convex/browser'
import type { FunctionReturnType } from 'convex/server'
import { api } from '../convex/_generated/api'
import type { Presentation } from '../lib/companion/presentation'
import { Presenter } from '../lib/companion/presenter'
import { tokenPattern, type Fragment } from '../lib/companion/protocol'
import { readSources, retainSources, type Source } from '../lib/companion/sources'

type Call = FunctionReturnType<typeof api.companion.sidebandCalls>[number]
type Status = 'connecting' | 'live' | 'reconnecting'
const SidebandSocket = WebSocket as unknown as new (url: string, options: Bun.WebSocketOptions) => WebSocket
type LiveEvent = {
    type?: unknown
    event_id?: unknown
    delta?: unknown
    start_ms?: unknown
    end_ms?: unknown
}

function readEvent(data: unknown): LiveEvent | undefined {
    if (typeof data !== 'string') {
        return
    }
    try {
        const event = JSON.parse(data)
        if (event && typeof event === 'object') {
            return event
        }
    } catch {
        return
    }
}

function readCaption(event: LiveEvent): Fragment | undefined {
    const speaker = event.type === 'session.input_transcript.delta' ? 'user' : event.type === 'session.output_transcript.delta' ? 'retenio' : null
    const { event_id: id, delta: text, start_ms: start, end_ms: end } = event
    if (
        !speaker ||
        typeof id !== 'string' ||
        !id ||
        typeof text !== 'string' ||
        !text ||
        typeof start !== 'number' ||
        typeof end !== 'number' ||
        !Number.isFinite(start) ||
        !Number.isFinite(end) ||
        start < 0 ||
        end < start
    ) {
        return
    }
    return { id, caption: { speaker, start, end, text: text.slice(0, 256) } }
}

class Sideband {
    private socket?: WebSocket
    private running = true
    private ended = false
    private status: Status = 'connecting'
    private publishedStatus?: Status
    private reconnectDelay = 500
    private reconnect?: ReturnType<typeof setTimeout>
    private flushInterval = setInterval(() => void this.flush(), 300)
    private inFlight = false
    private fragments: Fragment[] = []
    private sources: Source[] = []
    private presentation?: Presentation
    private presenter: Presenter

    constructor(
        private client: ConvexClient,
        private secret: string,
        private apiKey: string,
        private call: Call
    ) {
        this.presenter = new Presenter(apiKey, (presentation) => {
            this.presentation = presentation
            void this.flush()
        })
        void client
            .query(api.companion.sidebandSnapshot, { secret, ...call })
            .catch(() => null)
            .then((snapshot) => this.presenter.restore(snapshot))
        this.connect()
    }

    stop() {
        this.running = false
        clearTimeout(this.reconnect)
        clearInterval(this.flushInterval)
        this.socket?.close()
        this.presenter.stop()
        this.fragments = []
        this.sources = []
    }

    private connect() {
        const url = `wss://api.openai.com/v1/live/sessions/${encodeURIComponent(this.call.sessionId)}/attach`
        const socket = new SidebandSocket(url, { headers: { Authorization: `Bearer ${this.apiKey}` } })
        this.socket = socket
        socket.addEventListener('open', () => {
            if (this.running) {
                this.status = 'live'
            }
        })
        socket.addEventListener('message', ({ data }) => {
            if (!this.running || this.ended) {
                return
            }
            const event = readEvent(data)
            if (!event) {
                return
            }
            this.reconnectDelay = 500
            if (event.type === 'session.closed') {
                this.ended = true
                socket.close()
                void this.flush()
                return
            }
            const caption = readCaption(event)
            if (caption) {
                this.fragments = [...this.fragments.slice(-319), caption]
                this.presenter.receive(caption)
            }
            if (event.type === 'response.event') {
                const sources = readSources(event)
                if (sources.length) {
                    this.sources = retainSources(this.sources, sources)
                }
            }
        })
        socket.addEventListener('close', () => {
            if (!this.running || this.ended) {
                return
            }
            this.status = 'reconnecting'
            this.reconnect = setTimeout(() => this.connect(), this.reconnectDelay)
            this.reconnectDelay = Math.min(this.reconnectDelay * 2, 15_000)
        })
        socket.addEventListener('error', () => socket.close())
    }

    private async flush() {
        const hasUpdates = this.ended || this.status !== this.publishedStatus || this.fragments.length > 0 || this.sources.length > 0 || this.presentation
        if (!this.running || this.inFlight || !hasUpdates) {
            return
        }
        const fragments = this.fragments.splice(0, 64)
        const sources = this.sources.splice(0)
        const presentation = this.presentation
        this.presentation = undefined
        const status = this.status
        const ended = this.ended
        this.inFlight = true
        try {
            await this.client.mutation(api.companion.updateSideband, {
                secret: this.secret,
                ...this.call,
                status,
                fragments,
                ...(sources.length ? { sources } : {}),
                ...(presentation ? { presentation } : {}),
                ended
            })
            this.publishedStatus = status
            if (ended) {
                this.stop()
            }
        } catch {
            if (this.running) {
                this.fragments = [...fragments, ...this.fragments].slice(-320)
                this.sources = retainSources(sources, this.sources)
                this.presentation ??= presentation
            }
        } finally {
            this.inFlight = false
        }
    }
}

const { NEXT_PUBLIC_CONVEX_URL: convexUrl, OPENAI_API_KEY: apiKey, RETENIO_COMPANION_SECRET: secret } = process.env
if (!convexUrl || !apiKey || !secret || !tokenPattern.test(secret)) {
    throw new Error('Configure NEXT_PUBLIC_CONVEX_URL, OPENAI_API_KEY, and RETENIO_COMPANION_SECRET.')
}

const client = new ConvexClient(convexUrl)
const feeds = new Map<string, Sideband>()
const unsubscribe = client.onUpdate(
    api.companion.sidebandCalls,
    { secret },
    (calls) => {
        const desired = new Map(calls.map((call) => [`${call.sessionId}:${call.pairId}`, call]))
        for (const [key, feed] of feeds) {
            if (!desired.has(key)) {
                feed.stop()
                feeds.delete(key)
            }
        }
        for (const [key, call] of desired) {
            if (!feeds.has(key)) {
                feeds.set(key, new Sideband(client, secret, apiKey, call))
            }
        }
    },
    () => {
        console.error('Unable to subscribe to paired calls. Check the Convex URL and companion secret.')
    }
)

async function stop() {
    unsubscribe()
    for (const feed of feeds.values()) {
        feed.stop()
    }
    await client.close()
}

process.once('SIGINT', () => void stop())
process.once('SIGTERM', () => void stop())
