This is a [Next.js](https://nextjs.org) project bootstrapped with [`create-next-app`](https://nextjs.org/docs/app/api-reference/cli/create-next-app).

## Getting Started

First, run the development server:

```bash
npm run dev
# or
yarn dev
# or
pnpm dev
# or
bun dev
```

Open [http://localhost:3000](http://localhost:3000) with your browser to see the result.

You can start editing the page by modifying `app/page.tsx`. The page auto-updates as you edit the file.

This project uses [`next/font`](https://nextjs.org/docs/app/building-your-application/optimizing/fonts) to automatically optimize and load [Geist](https://vercel.com/font), a new font family for Vercel.

## Learn More

To learn more about Next.js, take a look at the following resources:

- [Next.js Documentation](https://nextjs.org/docs) - learn about Next.js features and API.
- [Learn Next.js](https://nextjs.org/learn) - an interactive Next.js tutorial.

You can check out [the Next.js GitHub repository](https://github.com/vercel/next.js) - your feedback and contributions are welcome!

## Deploy on Vercel

The easiest way to deploy your Next.js app is to use the [Vercel Platform](https://vercel.com/new?utm_medium=default-template&filter=next.js&utm_source=create-next-app&utm_campaign=create-next-app-readme) from the creators of Next.js.

Check out our [Next.js deployment documentation](https://nextjs.org/docs/app/building-your-application/deploying) for more details.

## Run the iOS voice app

1. Add an OpenAI project key with GPT Live access as `OPENAI_API_KEY` in `.env.local`. Generate a separate random `RETENIO_VOICE_ACCESS_TOKEN` and set it in the same file.
2. Run `bun run dev` and open `apple/Retenio.xcodeproj` in Xcode.
3. In the Retenio scheme's **Run → Arguments → Environment Variables**, set `RETENIO_VOICE_ACCESS_TOKEN` to the same value. The simulator defaults to `http://localhost:3000`. For a physical iPhone, set `RETENIO_VOICE_BACKEND_URL` to the HTTPS origin of your running Next.js backend. Keep the OpenAI key on the backend.
4. Run the app, allow microphone access, and start a call. A physical iPhone uses CallKit. The simulator activates audio directly for development because it cannot start a CallKit call.

The access token is for private development. Keep it in local configuration and out of the app bundle. A distributed build needs app authentication before it can create paid voice sessions.

Use the Xcode previews in `apple/retenio/Playgrounds` to tune the call controls and waveform.
