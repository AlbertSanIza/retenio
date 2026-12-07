'use client'

import type { Spec } from '@json-render/core'
import { cn } from 'cn'
import { useMutation, useQuery } from 'convex/react'
import { QRCodeSVG } from 'qrcode.react'
import { useEffect, useRef, useState } from 'react'

import { CompanionDisplay } from '@/components/CompanionDisplay'
import { Button } from '@/components/ui/button'
import { Card, CardContent } from '@/components/ui/card'
import { api } from '@/convex/_generated/api'
import { captionTurns, retainFragments, type Caption, type Fragment } from '@/lib/companion/protocol'
import { retainSources, type Source } from '@/lib/companion/sources'

const themes = {
    Evergreen: '[--background:#101e1a] [--companion-glow:#17473d] [--muted-foreground:#c4cfc7] [--primary:#a8e3ce]',
    Midnight: '[--background:#0d1728] [--companion-glow:#1c365c] [--muted-foreground:#c0ccdf] [--primary:#a9d0ff]',
    Plum: '[--background:#201321] [--companion-glow:#492741] [--muted-foreground:#ddd0dc] [--primary:#f5bde3]'
}

const sidebarTitleClass = 'mb-5 text-[clamp(1.4rem,3vw,1.8rem)] leading-tight font-semibold tracking-tight text-balance'

export function WebCompanion({ screenId, saveScreenId }: { screenId: string; saveScreenId: boolean }) {
    const pair = useQuery(api.get.pair, { screenId }) ?? null
    const startedAt = pair?.callStartedAt
    const [endedCall, setEndedCall] = useState<number>()
    const unpair = useMutation(api.session.unpair)
    const theme = pair?.theme ?? 'Evergreen'

    useEffect(() => {
        if (saveScreenId) {
            window.cookieStore.set('retenio.companion.screenId', screenId).catch(console.error)
        }
    }, [screenId, saveScreenId])

    return (
        <main
            data-theme={theme}
            className={cn(
                'grid h-svh grid-rows-[1fr_auto_1fr] overflow-y-auto bg-background bg-[radial-gradient(ellipse_at_40%_0,var(--companion-glow),transparent_67%)] px-[clamp(1.25rem,5vw,4.5rem)] text-foreground scheme-dark',
                '[--border:#f8fffb29] [--card-foreground:var(--foreground)] [--card:color-mix(in_srgb,var(--background)_84%,var(--primary))] [--foreground:#f7f5ee] [--input:var(--border)] [--muted:#f8fffb14] [--ring:var(--primary)]',
                themes[theme]
            )}
        >
            {startedAt && startedAt !== endedCall ? (
                <LiveCompanion key={startedAt} startedAt={startedAt} onEnd={setEndedCall} />
            ) : (
                <section className="row-start-2 flex max-w-full flex-col items-center gap-6 justify-self-center py-[clamp(2rem,7vh,5rem)] min-[521px]:flex-row min-[521px]:gap-8">
                    <h1 className="text-[clamp(3.5rem,8vw,6rem)] leading-none font-semibold tracking-[-0.065em]">Retenio</h1>
                    {pair === null && (
                        <Card className="bg-white">
                            <CardContent>
                                <QRCodeSVG
                                    level="M"
                                    role="img"
                                    title="QR code to connect this screen to Retenio"
                                    className="aspect-square w-53 max-w-full rounded-lg"
                                    size={212}
                                    value={`retenio:companion:${screenId}`}
                                />
                            </CardContent>
                        </Card>
                    )}
                </section>
            )}
            <footer className="row-start-3 grid justify-items-end gap-2 self-end pb-4">
                {pair && (
                    <Button variant="outline" className="h-11" onClick={() => unpair({ screenId }).catch(console.error)}>
                        Disconnect screen
                    </Button>
                )}
                <p className="text-sm text-muted-foreground">
                    ID <code className="font-mono">{screenId.slice(-8)}</code>
                </p>
            </footer>
        </main>
    )
}

function LiveCompanion({ startedAt, onEnd }: { startedAt: number; onEnd: (startedAt: number) => void }) {
    const [fragments, setFragments] = useState<Fragment[]>([])
    const [sources, setSources] = useState<Source[]>([])
    const [display, setDisplay] = useState<Spec | null>(null)

    useEffect(() => {
        const stream = new EventSource(`/api/companion?call=${startedAt}`)
        stream.onmessage = ({ data }) => {
            const update = JSON.parse(data) as { fragment?: Fragment; sources?: Source[]; display?: Spec | null }
            if (update.fragment) {
                const fragment = update.fragment
                setFragments((current) => retainFragments(current, [fragment]))
            }
            if (update.sources) {
                const sources = update.sources
                setSources((current) => retainSources(current, sources))
            }
            if (update.display !== undefined) {
                setDisplay(update.display)
            }
        }
        stream.addEventListener('ended', () => {
            stream.close()
            onEnd(startedAt)
        })
        return () => stream.close()
    }, [startedAt, onEnd])

    return (
        <div className="row-start-2 mx-auto w-full max-w-272 min-w-0 py-8">
            <div
                className={cn(
                    'grid w-full gap-8',
                    display
                        ? 'min-[740px]:grid-cols-[minmax(0,1.7fr)_minmax(0,1fr)]'
                        : sources.length
                          ? 'min-[740px]:grid-cols-[minmax(0,2.5fr)_minmax(12rem,1fr)]'
                          : 'mx-auto max-w-184'
                )}
            >
                {display && <CompanionDisplay spec={display} />}
                <div className={display ? 'grid min-w-0 gap-7' : 'contents'}>
                    <Transcript captions={captionTurns(fragments)} compact={!!display} />
                    {!!sources.length && <CallSources sources={sources} />}
                </div>
            </div>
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
        if (view && follow.current) {
            view.scrollTop = view.scrollHeight
        }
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
