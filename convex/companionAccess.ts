import { Presence } from '@convex-dev/presence'

import { components } from './_generated/api'
import type { Id } from './_generated/dataModel'
import type { MutationCtx } from './_generated/server'
import { callForDevice } from './get'

export const presence = new Presence(components.presence)

export async function clearCallFeed(ctx: MutationCtx, deviceId: Id<'devices'>) {
    const call = await callForDevice(ctx, deviceId)
    if (call?.feed) {
        await ctx.db.patch('companionCalls', call._id, { feed: undefined })
    }
}
