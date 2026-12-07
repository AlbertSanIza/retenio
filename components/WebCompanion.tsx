'use client'

import { Button } from '@/components/ui/button'
import { Card, CardContent } from '@/components/ui/card'
import { api } from '@/convex/_generated/api'
import { cn } from 'cn'
import { useMutation, useQuery } from 'convex/react'
import { QRCodeSVG } from 'qrcode.react'
import { useEffect, useState } from 'react'

const themes = {
    Evergreen: '[--background:#101e1a] [--companion-glow:#17473d] [--muted-foreground:#c4cfc7] [--primary:#a8e3ce]',
    Midnight: '[--background:#0d1728] [--companion-glow:#1c365c] [--muted-foreground:#c0ccdf] [--primary:#a9d0ff]',
    Plum: '[--background:#201321] [--companion-glow:#492741] [--muted-foreground:#ddd0dc] [--primary:#f5bde3]'
}
export function WebCompanion({ screenId, saveScreenId }: { screenId: string; saveScreenId: boolean }) {
    const unpair = useMutation(api.session.unpair)
    const [disconnecting, setDisconnecting] = useState(false)
    const [error, setError] = useState('')
    const pairedTheme = useQuery(api.get.theme, { screenId })
    const theme = pairedTheme ?? 'Evergreen'
    const pairingCode = `retenio:companion:${screenId}`

    useEffect(() => {
        if (saveScreenId) {
            const secure = window.location.protocol === 'https:' ? '; Secure' : ''
            document.cookie = `retenio.companion.screenId=${screenId}; Path=/; Max-Age=31536000; SameSite=Lax${secure}`
        }
    }, [screenId, saveScreenId])

    async function disconnect() {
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
                    <Card className="bg-white">
                        <CardContent>
                            <QRCodeSVG
                                level="M"
                                role="img"
                                title="QR code to connect this screen to Retenio"
                                className="aspect-square w-53 max-w-full rounded-lg"
                                size={212}
                                value={pairingCode}
                            />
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
