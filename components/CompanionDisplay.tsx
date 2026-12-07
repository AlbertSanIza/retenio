import { defineCatalog, type Spec } from '@json-render/core'
import { createRenderer } from '@json-render/react'
import { schema } from '@json-render/react/schema'
import Image from 'next/image'
import { useState, type ReactNode } from 'react'
import { z } from 'zod'

import { Button } from '@/components/ui/button'
import { Card, CardContent, CardHeader } from '@/components/ui/card'
import type { VisualReference } from '@/lib/companion/presentation'

const catalog = defineCatalog(schema, {
    components: {
        Stack: { props: z.object({}), slots: ['default'] },
        Columns: { props: z.object({}), slots: ['default'] },
        Quiz: {
            props: z.object({ question: z.string(), choices: z.array(z.string()), hint: z.string().optional(), answer: z.string().optional() })
        },
        Options: { props: z.object({ title: z.string(), choices: z.array(z.string()) }) },
        ImageGallery: {
            props: z.object({
                title: z.string(),
                images: z.array(z.object({ url: z.string(), source: z.string(), caption: z.string() })).optional()
            })
        },
        Notes: { props: z.object({ title: z.string(), points: z.array(z.string()) }) }
    },
    actions: {}
})

const DisplayRenderer = createRenderer(catalog, {
    Stack: ({ children }) => <div className="grid min-w-0 gap-5">{children}</div>,
    Columns: ({ children }) => <div className="grid min-w-0 gap-5 @min-[35rem]:auto-cols-fr @min-[35rem]:grid-flow-col">{children}</div>,
    Quiz: ({ element: { props } }) => (
        <Panel id="study-question" title={props.question} label="Practice question">
            {props.choices.length > 0 && <Choices items={props.choices} label="Answer choices" />}
            <div className="mt-5 border-t pt-4 text-base" aria-live="polite">
                {props.answer || props.hint ? (
                    <>
                        <p className="mb-2 text-sm font-semibold text-primary">{props.answer ? 'Answer' : 'Hint'}</p>
                        <p>{props.answer || props.hint}</p>
                    </>
                ) : (
                    <p className="text-sm text-muted-foreground">Waiting for your answer…</p>
                )}
            </div>
        </Panel>
    ),
    Options: ({ element: { props } }) => (
        <Panel id="spoken-options" title={props.title}>
            <Choices items={props.choices} />
        </Panel>
    ),
    ImageGallery: ({ element: { props } }) => (
        <Panel id="visual-reference" title={props.title}>
            {props.images?.length ? (
                <ReferenceImages key={props.title} images={props.images} />
            ) : (
                <p className="text-muted-foreground" role="status">
                    {props.images ? 'No visual found.' : 'Looking for a visual…'}
                </p>
            )}
        </Panel>
    ),
    Notes: ({ element: { props } }) => (
        <Panel id="spoken-notes" title={props.title}>
            <ul className="ml-5 list-disc space-y-2">
                {props.points.map((point) => (
                    <li key={point}>{point}</li>
                ))}
            </ul>
        </Panel>
    )
})

export function CompanionDisplay({ spec }: { spec: Spec }) {
    return (
        <div className="@container min-w-0">
            <DisplayRenderer spec={spec} />
        </div>
    )
}

function Panel({ id, title, label, children }: { id: string; title: string; label?: string; children: ReactNode }) {
    return (
        <section className="min-w-0 self-start" aria-labelledby={id}>
            <Card className="wrap-anywhere ring-border [--card-spacing:clamp(1.15rem,4vw,2.5rem)]">
                <CardHeader>
                    {label && <p className="text-sm font-semibold text-primary">{label}</p>}
                    <h2 id={id} className="text-[clamp(1.8rem,4vw,2.75rem)] leading-tight font-semibold tracking-tight text-balance">
                        {title}
                    </h2>
                </CardHeader>
                <CardContent>{children}</CardContent>
            </Card>
        </section>
    )
}

function Choices({ items, label }: { items: string[]; label?: string }) {
    return (
        <ul className="grid gap-2" aria-label={label}>
            {items.map((choice) => (
                <li key={choice} className="rounded-lg border px-3.5 py-3 text-base/6">
                    {choice}
                </li>
            ))}
        </ul>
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
                                if (next !== -1) {
                                    setActive(next)
                                }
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
