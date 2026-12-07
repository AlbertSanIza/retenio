'use client'

import { Button } from '@/components/ui/button'
import { api } from '@/convex/_generated/api'
import { pairingPrefix, tokenPattern } from '@/lib/companion/protocol'
import { cn } from 'cn'
import { useMutation, useQuery } from 'convex/react'
import { ScanLine } from 'lucide-react'
import { QRCodeSVG } from 'qrcode.react'
import { useEffect, useState } from 'react'

const storageKey = 'retenio.companion'
const themes = {
    evergreen: '[--background:#101e1a] [--companion-glow:#17473d] [--muted-foreground:#c4cfc7] [--primary:#a8e3ce]',
    midnight: '[--background:#0d1728] [--companion-glow:#1c365c] [--muted-foreground:#c0ccdf] [--primary:#a9d0ff]',
    plum: '[--background:#201321] [--companion-glow:#492741] [--muted-foreground:#ddd0dc] [--primary:#f5bde3]'
}
const titleClass = 'text-[clamp(2.25rem,5vw,3.75rem)] leading-[1.04] font-semibold tracking-[-0.065em] text-balance'
type Keys = { viewerToken: string; pairingToken: string }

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

export function WebCompanion() {
    const create = useMutation(api.companion.createScreen)
    const forget = useMutation(api.companion.forgetScreen)
    const [screen, setScreen] = useState<Keys>()
    const [loading, setLoading] = useState(true)
    const [error, setError] = useState('')
    const state = useQuery(api.companion.screen, screen ? { viewerToken: screen.viewerToken } : 'skip')
    const paired = state?.paired === true
    const theme = paired ? state.theme : 'evergreen'

    useEffect(() => {
        let active = true
        async function openScreen() {
            const saved = readKeys()
            const keys = saved ?? { viewerToken: randomToken(), pairingToken: randomToken() }
            if (!saved) {
                writeKeys(keys)
                await create(keys)
            }
            if (active) setScreen(keys)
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
            await create(keys)
            writeKeys(keys)
            setScreen(keys)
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
                '[--border:#f8fffb29] [--foreground:#f7f5ee] [--input:var(--border)] [--muted:#f8fffb14] [--ring:var(--primary)]',
                themes[theme]
            )}
            data-theme={theme}
        >
            <header className="flex min-h-18 items-center justify-between gap-4 border-b">
                <h1 className="text-[1.65rem] font-bold tracking-[-0.065em]">Retenio</h1>
                <span
                    className="inline-flex items-center gap-2 text-right text-sm text-muted-foreground data-[connected=true]:text-primary"
                    role="status"
                    data-connected={paired}
                >
                    <span className="size-1.75 shrink-0 rounded-full bg-current" />
                    {paired ? 'iPhone paired' : 'Web companion'}
                </span>
            </header>
            <div className="grid content-center justify-items-center py-[clamp(2rem,7vh,5rem)]">
                {paired ? (
                    <section className="grid gap-3">
                        <h2 className={titleClass}>Connected to your iPhone.</h2>
                        <p className="text-muted-foreground">Change the theme in Retenio on your iPhone to see it here.</p>
                    </section>
                ) : (
                    <section className="grid w-full max-w-172 items-center justify-items-start gap-[clamp(1.5rem,7vw,4rem)] min-[521px]:grid-cols-[1fr_auto]">
                        <div className="grid gap-3">
                            <h2 className={titleClass}>Connect your iPhone.</h2>
                            <p className="text-muted-foreground">Open Web companion in Retenio, then scan this code.</p>
                        </div>
                        {screen && state?.paired === false ? (
                            <QRCodeSVG
                                className="aspect-square w-53 max-w-full rounded-xl"
                                role="img"
                                title="QR code to connect this screen to Retenio"
                                value={pairingPrefix + screen.pairingToken}
                                size={212}
                                level="M"
                                marginSize={4}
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
