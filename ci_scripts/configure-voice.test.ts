import { afterEach, expect, test } from 'bun:test'
import { mkdir, mkdtemp, rm, stat } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join } from 'node:path'

const directories: string[] = []
afterEach(async () => {
    await Promise.all(directories.splice(0).map((path) => rm(path, { recursive: true, force: true })))
})

async function run(overrides: Record<string, string | undefined> = {}) {
    const root = await mkdtemp(join(tmpdir(), 'Retenio CI test '))
    directories.push(root)
    await mkdir(join(root, 'retenio'))
    const file = join(root, 'retenio/LocalVoiceConfiguration.plist')
    const child = Bun.spawn(['bash', join(import.meta.dir, 'ci_post_clone.sh')], {
        env: {
            PATH: `${join(process.execPath, '..')}:${process.env.PATH}`,
            CI_XCODE_CLOUD: 'TRUE',
            CI_XCODEBUILD_ACTION: 'archive',
            CI_PRIMARY_REPOSITORY_PATH: root,
            ...overrides,
        },
        stdout: 'pipe',
        stderr: 'pipe',
    })
    const [code, stdout, stderr] = await Promise.all([child.exited, new Response(child.stdout).text(), new Response(child.stderr).text()])
    return { code, output: stdout + stderr, file }
}

test('archive writes a private plist without logging the key, including special characters', async () => {
    const key = 'dummy<&>"\'$(not-a-command)\\value'
    const result = await run({ OPENAI_API_KEY: `  ${key}\n` })
    expect(result.code).toBe(0)
    expect(result.output).not.toContain(key)
    const decode = Bun.spawn(['/usr/bin/plutil', '-convert', 'json', '-o', '-', result.file], { stdout: 'pipe' })
    expect(await new Response(decode.stdout).json()).toEqual({ OpenAIAPIKey: key })
    expect(await decode.exited).toBe(0)
    expect((await stat(result.file)).mode & 0o777).toBe(0o600)
})

test.each([undefined, '', ' \n '])('missing or blank key fails without producing a plist: %p', async (key) => {
    const result = await run({ OPENAI_API_KEY: key })
    expect(result.code).toBe(1)
    expect(await Bun.file(result.file).exists()).toBe(false)
})

test.each([{ CI_XCODE_CLOUD: undefined }, { CI_XCODEBUILD_ACTION: 'build-for-testing' }])('non-cloud or non-archive skips: %p', async (env) => {
    const result = await run(env)
    expect(result.code).toBe(0)
    expect(await Bun.file(result.file).exists()).toBe(false)
})

test('missing repository fails without logging the key', async () => {
    const result = await run({ OPENAI_API_KEY: 'dummy-private-value', CI_PRIMARY_REPOSITORY_PATH: undefined })
    expect(result.code).toBe(1)
    expect(result.output).not.toContain('dummy-private-value')
})
