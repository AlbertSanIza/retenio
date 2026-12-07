import { WebCompanion } from '@/components/WebCompanion'
import { cookies } from 'next/headers'
import { randomBytes } from 'node:crypto'
import { promisify } from 'node:util'

export const instant = false

const randomBytesAsync = promisify(randomBytes)

export default async function HomePage() {
    const savedScreenId = (await cookies()).get('retenio.companion.screenId')?.value.match(/^[a-f0-9]{64}$/)?.[0]
    const screenId = savedScreenId ?? (await randomBytesAsync(32)).toString('hex')

    return (
        <div className="absolute inset-0 overflow-hidden">
            <WebCompanion screenId={screenId} saveScreenId={!savedScreenId} />
        </div>
    )
}
