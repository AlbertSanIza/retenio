'use client'

import { Button } from '@/components/ui/button'
import { Card, CardContent } from '@/components/ui/card'
import { api } from '@/convex/_generated/api'
import { companionIdPattern, pairingPrefix } from '@/lib/companion/protocol'
import { cn } from 'cn'
import { useMutation, useQuery } from 'convex/react'
import { QRCodeSVG } from 'qrcode.react'
import { useState, useSyncExternalStore } from 'react'

const storageKey = 'retenio.companion.screenId'
const themes = {
    evergreen: '[--background:#101e1a] [--companion-glow:#17473d] [--muted-foreground:#c4cfc7] [--primary:#a8e3ce]',
    midnight: '[--background:#0d1728] [--companion-glow:#1c365c] [--muted-foreground:#c0ccdf] [--primary:#a9d0ff]',
    plum: '[--background:#201321] [--companion-glow:#492741] [--muted-foreground:#ddd0dc] [--primary:#f5bde3]'
}
let browserScreenId: string | undefined

function subscribeToScreenId(onChange: () => void) {
    if (!browserScreenId) {
        browserScreenId = Array.from(crypto.getRandomValues(new Uint8Array(32)), (byte) => byte.toString(16).padStart(2, '0')).join('')
        try {
            const saved = localStorage.getItem(storageKey)
            if (saved && companionIdPattern.test(saved)) browserScreenId = saved
            else localStorage.setItem(storageKey, browserScreenId)
        } catch {
            // The active tab can still pair when browser storage is unavailable.
        }
        onChange()
    }
    return () => {}
}

export function WebCompanion() {
    const unpair = useMutation(api.companion.unpairScreen)
    const screenId = useSyncExternalStore(
        subscribeToScreenId,
        () => browserScreenId,
        () => undefined
    )
    const [disconnecting, setDisconnecting] = useState(false)
    const [error, setError] = useState('')
    const pairedTheme = useQuery(api.companion.screen, screenId ? { screenId } : 'skip')
    const theme = pairedTheme ?? 'evergreen'
    const pairingCode = screenId ? pairingPrefix + screenId : undefined

    async function disconnect() {
        if (!screenId) return
        setError('')
        setDisconnecting(true)
        try {
            await unpair({ screenId })
        } catch {
            setError('Couldn’t disconnect this screen. Try again.')
        } finally {
            setDisconnecting(false)
        }
    }

    return (
        <main
            className={cn(
                'grid min-h-svh grid-rows-[1fr_auto_1fr] bg-background bg-[radial-gradient(ellipse_at_40%_0,var(--companion-glow),transparent_67%)] px-[clamp(1.25rem,5vw,4.5rem)] text-foreground scheme-dark',
                '[--border:#f8fffb29] [--foreground:#f7f5ee] [--input:var(--border)] [--muted:#f8fffb14] [--ring:var(--primary)]',
                themes[theme]
            )}
            data-theme={theme}
        >
            <div className="row-start-2 grid justify-items-center py-[clamp(2rem,7vh,5rem)]">
                <section className="grid w-fit max-w-full items-center justify-items-center gap-6 min-[521px]:grid-cols-[auto_auto] min-[521px]:gap-8">
                    <h1 className="text-[clamp(3.5rem,8vw,6rem)] leading-none font-semibold tracking-[-0.065em]">Retenio</h1>
                    <Card className={pairingCode ? 'bg-white' : 'bg-transparent ring-0'}>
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
                {error && (
                    <p className="mt-4 text-red-200" role="alert">
                        {error}
                    </p>
                )}
            </div>
            <footer className="row-start-3 flex min-h-18 flex-wrap items-center justify-end gap-3 self-end">
                {pairedTheme && (
                    <>
                        <p className="text-sm text-muted-foreground" role="status">
                            Connected to your iPhone
                        </p>
                        <Button variant="outline" className="h-11" onClick={disconnect} disabled={disconnecting}>
                            Disconnect screen
                        </Button>
                    </>
                )}
            </footer>
        </main>
    )
}
