import { Presence } from '@convex-dev/presence'
import { ConvexError } from 'convex/values'
import { tokenPattern } from '../lib/companion/protocol'
import { components } from './_generated/api'
import type { QueryCtx } from './_generated/server'

export const presence = new Presence(components.presence)

export async function sha256(value: string) {
    const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(value))
    return Array.from(new Uint8Array(digest), (byte) => byte.toString(16).padStart(2, '0')).join('')
}

export async function tokenHash(token: string) {
    if (!tokenPattern.test(token)) throw new ConvexError('Invalid companion token.')
    return sha256(token)
}

export async function findScreen(ctx: QueryCtx, viewerToken: string) {
    const viewerHash = await tokenHash(viewerToken)
    return ctx.db
        .query('companionScreens')
        .withIndex('by_viewer', (q) => q.eq('viewerHash', viewerHash))
        .unique()
}
