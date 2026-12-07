'use client'

import { api } from '@/convex/_generated/api'
import { pairingPrefix, tokenPattern, type Caption } from '@/lib/companion/protocol'
import usePresence from '@convex-dev/presence/react'
import { useMutation, useQuery } from 'convex/react'
import { ScanLine } from 'lucide-react'
import Image from 'next/image'
import QRCode from 'qrcode'
import { useEffect, useRef, useState } from 'react'
import styles from './web-companion.module.css'

const storageKey = 'retenio.companion'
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
        <main className={styles.page} data-theme={paired ? state.theme : 'evergreen'}>
            {paired && screen && <ScreenPresence room={state.screenId} viewerToken={screen.viewerToken} />}
            <header className={styles.header}>
                <h1 className={styles.wordmark}>Retenio</h1>
                <span className={styles.status} role="status" data-connected={paired}>
                    <span className={styles.dot} />
                    {status}
                </span>
            </header>
            <div className={styles.content}>
                {call ? (
                    <Transcript key={call.startedAt} captions={call.captions} />
                ) : paired ? (
                    <section className={styles.waiting}>
                        <h2>Ready when you are.</h2>
                        <p>Start a Retenio call on your iPhone to follow it here.</p>
                    </section>
                ) : (
                    <section className={styles.pairing}>
                        <div className={styles.pairCopy}>
                            <h2>Connect your iPhone.</h2>
                            <p>Open Web companion in Retenio, then scan this code.</p>
                        </div>
                        {screen && state?.paired === false ? (
                            <Image className={styles.qr} alt="QR code to connect this screen to Retenio" src={screen.qr} width={212} height={212} unoptimized />
                        ) : loading || (screen && state === undefined) ? (
                            <div className={styles.codePlaceholder} role="status">
                                Getting your code…
                            </div>
                        ) : (
                            <button className={styles.action} type="button" onClick={newCode}>
                                <ScanLine aria-hidden="true" size={17} /> Get a new QR code
                            </button>
                        )}
                    </section>
                )}
                {error && (
                    <p className={styles.error} role="alert">
                        {error}
                    </p>
                )}
            </div>
            {paired && (
                <footer className={styles.footer}>
                    <button className={styles.action} type="button" onClick={disconnect} disabled={loading}>
                        Disconnect screen
                    </button>
                </footer>
            )}
        </main>
    )
}

function ScreenPresence({ room, viewerToken }: { room: string; viewerToken: string }) {
    usePresence(api.presence, room, viewerToken, 5000)
    return null
}

function Transcript({ captions }: { captions: Caption[] }) {
    const scroll = useRef<HTMLDivElement>(null)
    const follow = useRef(true)
    useEffect(() => {
        const view = scroll.current
        if (view && follow.current) view.scrollTop = view.scrollHeight
    }, [captions])

    return (
        <section className={styles.transcript} aria-labelledby="live-transcript">
            <h2 id="live-transcript">Live transcript</h2>
            <div
                ref={scroll}
                className={styles.turns}
                onScroll={(event) => {
                    const view = event.currentTarget
                    follow.current = view.scrollHeight - view.scrollTop - view.clientHeight < 48
                }}
            >
                {captions.length ? (
                    <ol>
                        {captions.map(({ speaker, start, text }, index) => (
                            <li key={`${speaker}:${start}:${index}`} data-speaker={speaker}>
                                <p className={styles.speaker}>{speaker === 'user' ? 'You' : 'Retenio'}</p>
                                <p>{text}</p>
                            </li>
                        ))}
                    </ol>
                ) : (
                    <p className={styles.captionPlaceholder}>Captions will appear here as you talk.</p>
                )}
            </div>
        </section>
    )
}
