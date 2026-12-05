import { SpeedInsights } from '@vercel/speed-insights/next'
import type { Metadata } from 'next'
import { Geist } from 'next/font/google'

import '@/app/globals.css'
import { ConvexClientProvider } from '@/components/ConvexClientProvider'

const geistSans = Geist({ variable: '--font-geist-sans', subsets: ['latin'] })

export const metadata: Metadata = {
    title: 'Retenio'
}

export default function RootLayout({ children }: LayoutProps<'/'>) {
    return (
        <html lang="en" className={`${geistSans.variable} h-full antialiased`}>
            <body className="flex min-h-full flex-col">
                <ConvexClientProvider>
                    {children}
                    <SpeedInsights />
                </ConvexClientProvider>
            </body>
        </html>
    )
}
