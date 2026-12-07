'use client'

import { Button } from '@/components/ui/button'
import { Card, CardContent, CardHeader } from '@/components/ui/card'
import { api } from '@/convex/_generated/api'
import type { StudyCard, VisualReference } from '@/lib/companion/presentation'
import { pairingPrefix, tokenPattern, type Caption } from '@/lib/companion/protocol'
import type { Source } from '@/lib/companion/sources'
import usePresence from '@convex-dev/presence/react'
import { cn } from 'cn'
import { useMutation, useQuery } from 'convex/react'
import { ScanLine } from 'lucide-react'
import Image from 'next/image'
import QRCode from 'qrcode'
import { useEffect, useRef, useState } from 'react'

const storageKey = 'retenio.companion'
const themes = {
    evergreen: '[--background:#101e1a] [--companion-glow:#17473d] [--muted-foreground:#c4cfc7] [--primary:#a8e3ce]',
    midnight: '[--background:#0d1728] [--companion-glow:#1c365c] [--muted-foreground:#c0ccdf] [--primary:#a9d0ff]',
    plum: '[--background:#201321] [--companion-glow:#492741] [--muted-foreground:#ddd0dc] [--primary:#f5bde3]'
}
const titleClass = 'text-[clamp(2.25rem,5vw,3.75rem)] leading-[1.04] font-semibold tracking-[-0.065em] text-balance'
const sidebarTitleClass = 'mb-5 text-[clamp(1.4rem,3vw,1.8rem)] leading-tight font-semibold tracking-tight text-balance'
type Keys = { viewerToken: string; pairingToken: string }
type Screen = Keys & { qr: string }

function randomToken() {
    return Array.from(crypto.getRandomValues(new Uint8Array(32)), (byte) => byte.toString(16).padStart(2, '0')).join('')
}

function readKeys(): Keys | undefined {
    try {
        const saved = JSON.parse(localStorage.getItem(storageKey) ?? 'null')
        if (
            typeof saved?.viewerToken === 'string' &&
            typeof saved?.pairingToken === 'string' &&
            tokenPattern.test(saved.viewerToken) &&
            tokenPattern.test(saved.pairingToken)
        )
            return saved
    } catch {
        // The active tab can still pair when browser storage is unavailable.
    }
}

function writeKeys(keys: Keys) {
    try {
        localStorage.setItem(storageKey, JSON.stringify(keys))
    } catch {
        // Storage is optional for the active tab.
    }
}

async function makeScreen(keys: Keys): Promise<Screen> {
    const qr = await QRCode.toDataURL(pairingPrefix + keys.pairingToken, { width: 420, margin: 4, errorCorrectionLevel: 'M' })
    return { ...keys, qr }
}

export function WebCompanion() {
    const create = useMutation(api.companion.createScreen)
    const forget = useMutation(api.companion.forgetScreen)
    const [screen, setScreen] = useState<Screen>()
    const [loading, setLoading] = useState(true)
    const [error, setError] = useState('')
    const state = useQuery(api.companion.screen, screen ? { viewerToken: screen.viewerToken } : 'skip')
    const paired = state?.paired === true
    const call = paired ? state.call : null
    const theme = paired ? state.theme : 'evergreen'
    const status =
        call?.status === 'live'
            ? 'Live call'
            : call?.status === 'reconnecting'
              ? 'Reconnecting'
              : call
                ? 'Connecting to call'
                : paired
                  ? 'iPhone paired'
                  : 'Web companion'

    useEffect(() => {
        let active = true
        async function openScreen() {
            const saved = readKeys()
            const keys = saved ?? { viewerToken: randomToken(), pairingToken: randomToken() }
            if (!saved) {
                writeKeys(keys)
                await create(keys)
            }
            const screen = await makeScreen(keys)
            if (active) setScreen(screen)
        }
        void openScreen()
            .catch(() => {
                if (active) setError('Couldn’t load the pairing code. Try again.')
            })
            .finally(() => {
                if (active) setLoading(false)
            })
        return () => {
            active = false
        }
    }, [create])

    async function newCode() {
        setLoading(true)
        setError('')
        try {
            const keys = { viewerToken: randomToken(), pairingToken: randomToken() }
            const [screen] = await Promise.all([makeScreen(keys), create(keys)])
            writeKeys(keys)
            setScreen(screen)
        } catch {
            setError('Couldn’t load the pairing code. Try again.')
        } finally {
            setLoading(false)
        }
    }

    async function disconnect() {
        if (!screen) return
        setError('')
        setLoading(true)
        try {
            await forget({ viewerToken: screen.viewerToken })
        } catch {
            setError('Couldn’t disconnect this screen. Try again.')
        } finally {
            setLoading(false)
        }
    }

    return (
        <main
            className={cn(
                'grid min-h-svh grid-rows-[auto_1fr_auto] bg-background bg-[radial-gradient(ellipse_at_40%_0,var(--companion-glow),transparent_67%)] px-[clamp(1.25rem,5vw,4.5rem)] text-foreground scheme-dark',
                '[--border:#f8fffb29] [--card-foreground:var(--foreground)] [--card:color-mix(in_srgb,var(--background)_84%,var(--primary))] [--foreground:#f7f5ee] [--input:var(--border)] [--muted:#f8fffb14] [--ring:var(--primary)]',
                themes[theme]
            )}
            data-theme={theme}
        >
            {paired && screen && <ScreenPresence room={state.screenId} viewerToken={screen.viewerToken} />}
            <header className="flex min-h-18 items-center justify-between gap-4 border-b">
                <h1 className="text-[1.65rem] font-bold tracking-[-0.065em]">Retenio</h1>
                <span
                    className="inline-flex items-center gap-2 text-right text-sm text-muted-foreground data-[connected=true]:text-primary"
                    role="status"
                    data-connected={paired}
                >
                    <span className="size-1.75 shrink-0 rounded-full bg-current" />
                    {status}
                </span>
            </header>
            <div className="grid content-center justify-items-center py-[clamp(2rem,7vh,5rem)]">
                {call ? (
                    <div
                        className={cn(
                            'grid w-full gap-8',
                            call.card
                                ? 'max-w-272 min-[740px]:grid-cols-[minmax(0,1.7fr)_minmax(0,1fr)]'
                                : call.sources?.length
                                  ? 'max-w-272 min-[740px]:grid-cols-[minmax(0,2.5fr)_minmax(12rem,1fr)] min-[740px]:gap-x-[clamp(2rem,5vw,4rem)]'
                                  : 'max-w-184'
                        )}
                    >
                        {call.card && <VisualCard card={call.card} />}
                        <div className={call.card ? 'grid min-w-0 gap-7' : 'contents'}>
                            <Transcript key={call.startedAt} captions={call.captions} compact={!!call.card} />
                            {!!call.sources?.length && <CallSources sources={call.sources} />}
                        </div>
                    </div>
                ) : paired ? (
                    <section className="grid gap-3">
                        <h2 className={titleClass}>Ready when you are.</h2>
                        <p className="text-muted-foreground">Start a Retenio call on your iPhone to follow it here.</p>
                    </section>
                ) : (
                    <section className="grid w-full max-w-172 items-center justify-items-start gap-[clamp(1.5rem,7vw,4rem)] min-[521px]:grid-cols-[1fr_auto]">
                        <div className="grid gap-3">
                            <h2 className={titleClass}>Connect your iPhone.</h2>
                            <p className="text-muted-foreground">Open Web companion in Retenio, then scan this code.</p>
                        </div>
                        {screen && state?.paired === false ? (
                            <Image
                                className="aspect-square w-53 max-w-full rounded-xl"
                                alt="QR code to connect this screen to Retenio"
                                src={screen.qr}
                                width={212}
                                height={212}
                                unoptimized
                            />
                        ) : loading || (screen && state === undefined) ? (
                            <div
                                className="grid aspect-square w-53 max-w-full place-items-center rounded-xl border p-4 text-center text-muted-foreground"
                                role="status"
                            >
                                Getting your code…
                            </div>
                        ) : (
                            <Button variant="outline" className="h-11" onClick={newCode}>
                                <ScanLine aria-hidden="true" data-icon="inline-start" /> Get a new QR code
                            </Button>
                        )}
                    </section>
                )}
                {error && (
                    <p className="mt-4 text-red-200" role="alert">
                        {error}
                    </p>
                )}
            </div>
            {paired && (
                <footer className="flex min-h-18 items-center justify-end border-t">
                    <Button variant="outline" className="h-11" onClick={disconnect} disabled={loading}>
                        Disconnect screen
                    </Button>
                </footer>
            )}
        </main>
    )
}

function ScreenPresence({ room, viewerToken }: { room: string; viewerToken: string }) {
    usePresence(api.presence, room, viewerToken, 5000)
    return null
}

function VisualCard({ card }: { card: StudyCard }) {
    const titleId = { quiz: 'study-question', options: 'spoken-options', images: 'visual-reference' }[card.kind]
    const title = card.kind === 'quiz' ? card.question : card.title || 'Options'

    return (
        <section className="min-w-0 self-start" aria-labelledby={titleId}>
            <Card className="wrap-anywhere ring-border [--card-spacing:clamp(1.15rem,4vw,2.5rem)]">
                <CardHeader>
                    {card.kind === 'quiz' && <p className="text-sm font-semibold text-primary">Practice question</p>}
                    <h2 id={titleId} className="text-[clamp(1.8rem,4vw,2.75rem)] leading-tight font-semibold tracking-tight text-balance">
                        {title}
                    </h2>
                </CardHeader>
                <CardContent>
                    {'choices' in card && card.choices.length > 0 && (
                        <ul className="grid gap-2" aria-label={card.kind === 'quiz' ? 'Answer choices' : undefined}>
                            {card.choices.map((choice) => (
                                <li key={choice} className="rounded-lg border px-3.5 py-3 text-base/6">
                                    {choice}
                                </li>
                            ))}
                        </ul>
                    )}
                    {card.kind === 'quiz' && (
                        <div className="mt-5 border-t pt-4 text-base" aria-live="polite">
                            {card.answer || card.hint ? (
                                <>
                                    <p className="mb-2 text-sm font-semibold text-primary">{card.answer ? 'Answer' : 'Hint'}</p>
                                    <p>{card.answer || card.hint}</p>
                                </>
                            ) : (
                                <p className="text-sm text-muted-foreground">Waiting for your answer…</p>
                            )}
                        </div>
                    )}
                    {card.kind === 'images' &&
                        (card.images?.length ? (
                            <ReferenceImages key={card.title} images={card.images} />
                        ) : (
                            <p className="text-muted-foreground" role="status">
                                {card.images ? 'No visual found.' : 'Looking for a visual…'}
                            </p>
                        ))}
                </CardContent>
            </Card>
        </section>
    )
}

function ReferenceImages({ images }: { images: VisualReference[] }) {
    const [active, setActive] = useState(0)
    const [failed, setFailed] = useState<string[]>([])
    const image = images[active] ?? images[0]!
    return (
        <div>
            <figure>
                <div className="relative grid aspect-4/3 max-h-[58vh] place-items-center overflow-hidden rounded-lg bg-background p-3">
                    {failed.includes(image.url) ? (
                        <p className="text-muted-foreground">Image unavailable. You can open the source below.</p>
                    ) : (
                        <Image
                            key={image.url}
                            className="object-contain"
                            src={image.url}
                            alt={image.caption}
                            fill
                            loading="eager"
                            unoptimized
                            referrerPolicy="no-referrer"
                            onError={() => {
                                const unavailable = [...failed, image.url]
                                setFailed(unavailable)
                                const next = images.findIndex((option) => !unavailable.includes(option.url))
                                if (next !== -1) setActive(next)
                            }}
                        />
                    )}
                </div>
                <figcaption className="mt-3">
                    <p>{image.caption}</p>
                    <a className="mt-1.5 inline-block text-primary underline underline-offset-4" href={image.source} target="_blank" rel="noopener noreferrer">
                        {new URL(image.source).hostname}
                    </a>
                </figcaption>
            </figure>
            {images.length > 1 && (
                <div className="mt-4 flex flex-wrap gap-2" role="group" aria-label="Related visuals">
                    {images.map((option, index) => (
                        <Button
                            key={option.url}
                            variant="outline"
                            className="h-11 aria-pressed:border-primary aria-pressed:text-primary dark:aria-pressed:border-primary"
                            aria-pressed={image === option}
                            onClick={() => setActive(index)}
                        >
                            Image {index + 1}
                        </Button>
                    ))}
                </div>
            )}
        </div>
    )
}

function CallSources({ sources }: { sources: Source[] }) {
    return (
        <aside className="min-w-0" aria-labelledby="call-sources">
            <h2 id="call-sources" className={sidebarTitleClass}>
                Sources
            </h2>
            <ul className="divide-y border-y">
                {sources.map(({ url, title }) => (
                    <li className="py-3 wrap-anywhere" key={url}>
                        <a className="font-semibold text-primary underline underline-offset-4" href={url} target="_blank" rel="noopener noreferrer">
                            {title}
                        </a>
                        <p className="mt-1 text-xs text-muted-foreground">{new URL(url).hostname}</p>
                    </li>
                ))}
            </ul>
        </aside>
    )
}

function Transcript({ captions, compact }: { captions: Caption[]; compact: boolean }) {
    const scroll = useRef<HTMLDivElement>(null)
    const follow = useRef(true)
    useEffect(() => {
        const view = scroll.current
        if (view && follow.current) view.scrollTop = view.scrollHeight
    }, [captions])

    return (
        <section className="min-w-0" aria-labelledby="live-transcript">
            <h2
                id="live-transcript"
                className={compact ? sidebarTitleClass : 'mb-5 text-[clamp(1.75rem,4vw,2.75rem)] leading-tight font-semibold tracking-tight'}
            >
                Live transcript
            </h2>
            <div
                ref={scroll}
                className={cn(
                    '[scrollbar-color:var(--border)_transparent] overflow-auto border-t pr-2',
                    compact ? 'max-h-[52svh] min-h-[min(24svh,16rem)]' : 'max-h-[60svh] min-h-[min(46svh,26rem)]'
                )}
                onScroll={(event) => {
                    const view = event.currentTarget
                    follow.current = view.scrollHeight - view.scrollTop - view.clientHeight < 48
                }}
            >
                {captions.length ? (
                    <ol>
                        {captions.map(({ speaker, start, text }, index) => (
                            <li key={`${speaker}:${start}:${index}`} className="border-b py-3 text-base/6 wrap-anywhere whitespace-pre-wrap">
                                <p className={cn('mb-1 text-xs font-semibold', speaker === 'user' ? 'text-orange-200' : 'text-primary')}>
                                    {speaker === 'user' ? 'You' : 'Retenio'}
                                </p>
                                <p>{text}</p>
                            </li>
                        ))}
                    </ol>
                ) : (
                    <p className="py-4 text-muted-foreground">Captions will appear here as you talk.</p>
                )}
            </div>
        </section>
    )
}
