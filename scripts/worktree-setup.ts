import { $, file, write } from 'bun'

await write('.env.local', file(`${process.env.T3CODE_PROJECT_ROOT}/.env.local`))
await $`bun install`
