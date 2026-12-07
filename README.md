# Retenio

## Install

```bash
bun install
```

## Develop

```bash
# next.js
bun dev

# convex
bun convex
```

## Test

```bash
bun test:ios
```

Run `bun run test:ios` with an iOS 27.2 iPhone simulator installed. The suite tests the app’s settings and call flows with local voice fixtures. It uses no OpenAI credentials.

Set `RETENIO_TEST_DESTINATION` to an Xcode destination string to select a specific simulator.
