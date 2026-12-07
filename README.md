# Retenio

## Install

```bash
bun install
```

## Development

```bash
# next.js
bun dev

# convex
bun convex
```

## Web companion

Open the website, then choose **Web companion** in the Apple app to scan and confirm the QR code. You can pair before or during a call. The browser remembers the pairing and follows the phone’s theme.

Convex handles pairing and browser presence. During a call, a separate Bun worker attaches directly to the existing GPT-Live session while the paired screen is online. It publishes bounded caption updates. Captions clear when the call ends or the screen is disconnected.

The paired screen can show lookup sources, practice questions, hints, answers, and spoken options. Ask Retenio to show a photo or diagram to search for sourced visuals during the call.

Set `RETENIO_COMPANION_SECRET` to the same randomly generated 64-character lowercase hex string in the Next.js environment, the Convex deployment, and the worker. The worker also uses `NEXT_PUBLIC_CONVEX_URL` and the same OpenAI project key as the voice session route.

```bash
# Run alongside Next.js and Convex. Keep one worker running per deployment.
bun run companion
```

For local testing with the simulator, use the website on port 3000. Physical builds use the deployed Retenio API.

## Apple app tests

Run `bun run test:ios` with an iOS 27.2 iPhone simulator installed. The suite tests the app’s settings and call flows with local voice fixtures. It uses no OpenAI credentials.

Set `RETENIO_TEST_DESTINATION` to an Xcode destination string to select a specific simulator.
