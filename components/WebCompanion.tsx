'use client'

import { cn } from 'cn'
import { useMutation, useQuery } from 'convex/react'
import { QRCodeSVG } from 'qrcode.react'
import { useEffect } from 'react'

import { Button } from '@/components/ui/button'
import { Card, CardContent } from '@/components/ui/card'
import { api } from '@/convex/_generated/api'

const themes = {
    Evergreen: '[--background:#101e1a] [--companion-glow:#17473d] [--muted-foreground:#c4cfc7] [--primary:#a8e3ce]',
    Midnight: '[--background:#0d1728] [--companion-glow:#1c365c] [--muted-foreground:#c0ccdf] [--primary:#a9d0ff]',
    Plum: '[--background:#201321] [--companion-glow:#492741] [--muted-foreground:#ddd0dc] [--primary:#f5bde3]'
}

export function WebCompanion({ screenId, saveScreenId }: { screenId: string; saveScreenId: boolean }) {
    const pairedTheme = useQuery(api.get.theme, { screenId }) ?? null
    const unpair = useMutation(api.session.unpair)
    const theme = pairedTheme ?? 'Evergreen'

    useEffect(() => {
        if (saveScreenId) {
            window.cookieStore.set('retenio.companion.screenId', screenId).catch(console.error)
        }
    }, [screenId, saveScreenId])

    return (
        <main
            data-theme={theme}
            className={cn(
                'grid min-h-svh grid-rows-[1fr_auto_1fr] bg-background bg-[radial-gradient(ellipse_at_40%_0,var(--companion-glow),transparent_67%)] px-[clamp(1.25rem,5vw,4.5rem)] text-foreground scheme-dark',
                '[--border:#f8fffb29] [--foreground:#f7f5ee] [--input:var(--border)] [--muted:#f8fffb14] [--ring:var(--primary)]',
                themes[theme]
            )}
        >
            <section className="row-start-2 flex max-w-full flex-col items-center gap-6 justify-self-center py-[clamp(2rem,7vh,5rem)] min-[521px]:flex-row min-[521px]:gap-8">
                <h1 className="text-[clamp(3.5rem,8vw,6rem)] leading-none font-semibold tracking-[-0.065em]">Retenio</h1>
                {pairedTheme === null && (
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
            <footer className="row-start-3 grid justify-items-end gap-2 self-end pb-4">
                {pairedTheme && (
                    <div className="flex flex-wrap items-center justify-end gap-3">
                        <p className="text-sm text-muted-foreground" role="status">
                            Connected to your iPhone
                        </p>
                        <Button variant="outline" className="h-11" onClick={() => unpair({ screenId }).catch(console.error)}>
                            Disconnect screen
                        </Button>
                    </div>
                )}
                <p className="text-sm text-muted-foreground">
                    Screen ID <code className="font-mono">{screenId.slice(-8)}</code>
                </p>
            </footer>
        </main>
    )
}
