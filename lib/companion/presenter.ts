import { findVisualReferences, projectDisplay } from './display-model'
import { applyDisplayPlan, type Presentation, type VisualReference } from './presentation'
import { captionTurns, retainFragments, type Fragment } from './protocol'

export class Presenter {
    private active = true
    private ready = false
    private history: Fragment[] = []
    private current?: Presentation
    private pending?: ReturnType<typeof setTimeout>
    private firstPending = 0
    private projection?: AbortController
    private revision = 0
    private projectedRevision = -1
    private callerAt = -1
    private reviewedCallerAt = -1
    private lookup?: AbortController
    private result?: { requestedAt: number; images: VisualReference[] }

    constructor(
        private readonly apiKey: string,
        private readonly publish: (presentation: Presentation) => void
    ) {}

    restore(snapshot: { presentation?: Presentation; fragments: Fragment[] } | null) {
        if (!this.active) {
            return
        }
        const current = snapshot?.presentation
        this.current = current
        this.history = retainFragments(snapshot?.fragments ?? [], this.history)
        this.reviewedCallerAt = current?.through ?? -1
        this.callerAt = Math.max(this.callerAt, ...this.history.filter(({ caption }) => caption.speaker === 'user').map(({ caption }) => caption.end))
        this.ready = true
        const gallery = current?.panels.ImageGallery
        if (gallery && gallery.images === undefined) {
            this.search(gallery.requestedAt, gallery.title)
        }
        if (this.history.length) {
            this.schedule()
        }
    }

    receive(fragment: Fragment) {
        if (!this.active || this.history.some(({ id }) => id === fragment.id)) {
            return
        }
        this.history = retainFragments(this.history, [fragment])
        this.revision++
        if (fragment.caption.speaker === 'user') {
            this.callerAt = Math.max(this.callerAt, fragment.caption.end)
        }
        if (this.ready) {
            this.schedule()
        }
    }

    stop() {
        this.active = false
        clearTimeout(this.pending)
        this.projection?.abort()
        this.lookup?.abort()
    }

    private schedule() {
        clearTimeout(this.pending)
        this.firstPending ||= Date.now()
        const delay = Math.max(0, Math.min(650, this.firstPending + 1650 - Date.now()))
        this.pending = setTimeout(() => {
            this.firstPending = 0
            void this.project()
        }, delay)
    }

    private async project() {
        if (!this.active || this.projection || this.projectedRevision === this.revision) {
            return
        }
        const turns = captionTurns(this.history)
            .slice(-8)
            .map((turn) => ({ ...turn, text: turn.text.slice(-1000) }))
        if (!turns.length) {
            return
        }
        const revision = this.revision
        const callerAt = this.callerAt
        const controller = new AbortController()
        this.projection = controller
        this.projectedRevision = revision
        try {
            const plan = await projectDisplay(this.apiKey, turns, this.current, AbortSignal.any([controller.signal, AbortSignal.timeout(7000)]))
            if (!this.active || !plan || this.callerAt > callerAt) {
                return
            }
            this.reviewedCallerAt = callerAt
            const display = applyDisplayPlan(this.current, plan, turns)
            if (display) {
                const previousGallery = this.current?.panels.ImageGallery
                const gallery = display.panels.ImageGallery
                this.current = display
                this.publish(display)
                if (gallery?.requestedAt !== previousGallery?.requestedAt) {
                    this.lookup?.abort()
                    this.result = undefined
                    if (gallery) {
                        this.search(gallery.requestedAt, gallery.title)
                    }
                }
            }
            this.publishResult()
        } catch {
            // Voice, captions, and citations continue while a display update is unavailable.
        } finally {
            this.projection = undefined
            if (this.active && this.revision !== revision) {
                this.schedule()
            }
        }
    }

    private search(requestedAt: number, title: string) {
        const controller = new AbortController()
        this.lookup = controller
        void findVisualReferences(this.apiKey, title, controller.signal).then((images) => {
            if (!this.active || controller.signal.aborted) {
                return
            }
            this.result = { requestedAt, images }
            this.publishResult()
        })
    }

    private publishResult() {
        const result = this.result
        const current = this.current
        const gallery = current?.panels.ImageGallery
        if (!result || !current || !gallery || result.requestedAt !== gallery.requestedAt || this.callerAt > this.reviewedCallerAt) {
            return
        }
        this.current = { ...current, panels: { ...current.panels, ImageGallery: { ...gallery, images: result.images } } }
        this.result = undefined
        this.publish(this.current)
    }
}
