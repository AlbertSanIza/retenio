import { v } from 'convex/values'

import { query } from './_generated/server'
import { pairForScreen } from './session'

export const theme = query({
    args: { screenId: v.string() },
    handler: async (ctx, { screenId }) => (await pairForScreen(ctx, screenId))?.theme ?? null
})
