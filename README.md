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

Open `apple/Retenio.xcodeproj` in Xcode, run the app, and allow microphone access. Physical devices, including TestFlight builds, use `https://www.retenio.app` by default and use CallKit for call audio. Simulator defaults to `http://localhost:3000` and activates audio directly.

To test backend changes locally in Simulator, set `OPENAI_API_KEY` in `.env.local`, and run `bun run dev`. To override either default from Xcode, set `RETENIO_VOICE_BACKEND_URL` in the Retenio scheme’s **Run → Arguments → Environment Variables**.

The endpoint accepts requests without client credentials. Anyone who can reach it can start a billed GPT Live session.

Use the Xcode previews in `apple/retenio/Playgrounds` to tune the call controls and waveform.
