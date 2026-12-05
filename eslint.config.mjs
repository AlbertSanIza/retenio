import nextVitals from 'eslint-config-next/core-web-vitals'
import nextTs from 'eslint-config-next/typescript'
import betterTailwindcss from 'eslint-plugin-better-tailwindcss'
import { defineConfig, globalIgnores } from 'eslint/config'

const eslintConfig = defineConfig([
    ...nextVitals,
    ...nextTs,
    {
        plugins: { 'better-tailwindcss': betterTailwindcss },
        settings: {
            'better-tailwindcss': {
                entryPoint: './app/globals.css',
                rootFontSize: 16,
            },
        },
        rules: {
            'better-tailwindcss/enforce-canonical-classes': 'error',
        },
    },
    // Override default ignores of eslint-config-next.
    globalIgnores([
        // Default ignores of eslint-config-next:
        '.next/**',
        'out/**',
        'build/**',
        'next-env.d.ts',
    ]),
])

export default eslintConfig
