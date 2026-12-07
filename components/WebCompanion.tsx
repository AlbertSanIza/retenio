'use client'

import { Button } from '@/components/ui/button'
import { Card, CardContent } from '@/components/ui/card'
import { api } from '@/convex/_generated/api'
import { pairingPrefix, tokenPattern } from '@/lib/companion/protocol'
import { cn } from 'cn'
import { useMutation, useQuery } from 'convex/react'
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
    const [disconnecting, setDisconnecting] = useState(false)
    const [error, setError] = useState('')
    const state = useQuery(api.companion.screen, screen ? { viewerToken: screen.viewerToken } : 'skip')
    const paired = state?.paired === true
    const missingScreen = state === null
    const theme = paired ? state.theme : 'evergreen'
    const pairingCode = screen && state?.paired === false ? pairingPrefix + screen.pairingToken : undefined

    useEffect(() => {
        function syncSavedScreen(event: StorageEvent) {
            if (event.key !== storageKey) return
            const saved = readKeys()
            if (saved) {
                setScreen(saved)
                setError('')
            }
        }
        window.addEventListener('storage', syncSavedScreen)
        return () => window.removeEventListener('storage', syncSavedScreen)
    }, [])

    useEffect(() => {
        if (screen && !missingScreen) return

        let active = true
        let retry: ReturnType<typeof setTimeout> | undefined
        let keys: Keys | undefined
        async function openScreen() {
            try {
                if (!keys) {
                    const saved = readKeys()
                    if (saved && saved.viewerToken !== screen?.viewerToken) {
                        setScreen(saved)
                        setError('')
                        return
                    }
                    keys = { viewerToken: randomToken(), pairingToken: randomToken() }
                }
                await create(keys)
                if (!active) return
                writeKeys(keys)
                setScreen(keys)
                setError('')
            } catch {
                if (!active) return
                setError('Couldn’t load the pairing code. Trying again…')
                retry = setTimeout(() => void openScreen(), 5000)
            }
        }
        void openScreen()
        return () => {
            active = false
            clearTimeout(retry)
        }
    }, [create, missingScreen, screen])

    async function disconnect() {
        if (!screen) return
        setError('')
        setDisconnecting(true)
        try {
            await forget({ viewerToken: screen.viewerToken })
        } catch {
            setError('Couldn’t disconnect this screen. Try again.')
        } finally {
            setDisconnecting(false)
        }
    }

    return (
        <main
            className={cn(
                'grid min-h-svh grid-rows-[1fr_auto] bg-background bg-[radial-gradient(ellipse_at_40%_0,var(--companion-glow),transparent_67%)] px-[clamp(1.25rem,5vw,4.5rem)] text-foreground scheme-dark',
                '[--border:#f8fffb29] [--foreground:#f7f5ee] [--input:var(--border)] [--muted:#f8fffb14] [--ring:var(--primary)]',
                themes[theme]
            )}
            data-theme={theme}
        >
            <div className="grid content-center justify-items-center py-[clamp(2rem,7vh,5rem)]">
                {paired ? (
                    <section className="grid gap-3">
                        <h1 className={titleClass}>Connected to your iPhone.</h1>
                        <p className="text-muted-foreground">Change the theme in Retenio on your iPhone to see it here.</p>
                    </section>
                ) : (
                    <section className="grid w-fit max-w-full items-center justify-items-center gap-6 min-[521px]:grid-cols-[auto_auto] min-[521px]:gap-8">
                        <h1 className="text-[clamp(3.5rem,8vw,6rem)] leading-none font-semibold tracking-[-0.065em]">Retenio</h1>
                        <Card className="bg-white">
                            <CardContent>
                                {pairingCode ? (
                                    <QRCodeSVG
                                        level="M"
                                        role="img"
                                        title="QR code to connect this screen to Retenio"
                                        className="aspect-square w-53 max-w-full rounded-lg"
                                        size={212}
                                        value={pairingCode}
                                    />
                                ) : (
                                    <div className="aspect-square w-53 max-w-full" role="status">
                                        <span className="sr-only">Loading pairing code…</span>
                                    </div>
                                )}
                            </CardContent>
                        </Card>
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
                    <Button variant="outline" className="h-11" onClick={disconnect} disabled={disconnecting}>
                        Disconnect screen
                    </Button>
                </footer>
            )}
        </main>
    )
}
