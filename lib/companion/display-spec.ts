import type { Spec } from '@json-render/core'

import type { DisplayLayout, Presentation } from './presentation'

export function buildDisplaySpec({ layout, panels }: Presentation): Spec | null {
    if (!layout) {
        return null
    }

    const elements: Spec['elements'] = {}
    function add(node: DisplayLayout, key: string) {
        const { type } = node
        if (type === 'Stack' || type === 'Columns') {
            elements[key] = { type, props: {}, children: node.children.map((child, index) => add(child, `${key}-${index}`)) }
        } else {
            elements[key] = { type, props: { ...panels[type] } }
        }
        return key
    }

    return { root: add(layout, 'display'), elements }
}
