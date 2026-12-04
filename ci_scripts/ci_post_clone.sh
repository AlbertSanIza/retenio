#!/bin/bash
# Xcode Cloud requires this named shell entry point; build logic lives in TypeScript.
set +x
set -euo pipefail
if [[ "${CI_XCODE_CLOUD:-}" != TRUE || "${CI_XCODEBUILD_ACTION:-}" != archive ]]; then
    exit 0
fi
script_dir="$(cd "$(dirname "$0")" && pwd)"
if command -v bun >/dev/null 2>&1; then
    exec bun "$script_dir/configure-voice.ts"
fi
bootstrap_dir="$(mktemp -d)"
trap 'rm -rf "$bootstrap_dir"' EXIT
export BUN_INSTALL="$bootstrap_dir/bun"
curl --fail --silent --show-error --location https://bun.com/install --output "$bootstrap_dir/install.sh"
env -u OPENAI_API_KEY bash "$bootstrap_dir/install.sh" bun-v1.4.5
"$BUN_INSTALL/bin/bun" "$script_dir/configure-voice.ts"
