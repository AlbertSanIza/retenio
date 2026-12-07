import { $ } from 'bun'
import { resolve } from 'node:path'

const root = resolve(import.meta.dir, '..')
$.cwd(root)

let destination = process.env.RETENIO_TEST_DESTINATION

if (!destination) {
    const inventory: {
        devices: Record<string, { name: string; state: string; udid: string }[]>
    } = await $`xcrun simctl list devices available -j`.json()
    const phones = Object.entries(inventory.devices)
        .filter(([runtime]) => runtime.includes('iOS-27-2'))
        .flatMap(([, devices]) => devices)
        .filter((device) => device.name.startsWith('iPhone'))
    const phone = phones.find((device) => device.state === 'Booted') ?? phones[0]

    if (!phone) {
        console.error('Install an iOS 27.2 Simulator runtime to run tests.')
        process.exit(1)
    }
    destination = `platform=iOS Simulator,id=${phone.udid}`
}

const buildDir = process.env.RETENIO_BUILD_DIR || `${root}/build/tests`
const { exitCode } = await $`xcodebuild -project packages/apple/Retenio.xcodeproj -scheme Retenio -configuration Debug \
    -destination ${destination} -derivedDataPath ${buildDir} \
    -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO ${process.argv.slice(2)} test`.nothrow()

process.exit(exitCode)
