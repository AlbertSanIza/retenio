// Private TestFlight builds intentionally bundle this key. Never print its value.
if (process.env.CI_XCODE_CLOUD !== 'TRUE' || process.env.CI_XCODEBUILD_ACTION !== 'archive') {
    process.exit(0)
}

const key = process.env.OPENAI_API_KEY?.trim()
if (!key) {
    console.error('Archive requires the OPENAI_API_KEY secret in the Xcode Cloud workflow Environment settings.')
    process.exit(1)
}
const repository = process.env.CI_PRIMARY_REPOSITORY_PATH
if (!repository) {
    console.error('Xcode Cloud did not provide CI_PRIMARY_REPOSITORY_PATH.')
    process.exit(1)
}

// Use Apple’s plist serializer; pass the secret through stdin, never command arguments.
process.umask(0o077)
try {
    const result = Bun.spawn(['/usr/bin/plutil', '-convert', 'xml1', '-o', `${repository}/retenio/LocalVoiceConfiguration.plist`, '-'], {
        stdin: new Blob([JSON.stringify({ OpenAIAPIKey: key })]),
        stdout: 'ignore',
        stderr: 'ignore',
    })
    if ((await result.exited) !== 0) throw new Error('plist generation failed')
} catch {
    console.error('Could not generate voice configuration for the archive.')
    process.exit(1)
}
console.log('Voice configuration prepared for private distribution.')
