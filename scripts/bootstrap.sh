#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# -gt 1 || ( $# -eq 1 && "$1" != '--build-only' ) ]]; then
  echo 'Usage: ./scripts/bootstrap.sh [--build-only]' >&2; exit 2
fi
[[ "$(uname -s)" == Darwin ]] || { echo 'This app requires macOS 15 or newer.' >&2; exit 1; }
[[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 15 ]] || { echo 'macOS 15 or newer is required.' >&2; exit 1; }
for tool in node npm python3 swiftc xcrun iconutil codesign; do
  command -v "$tool" >/dev/null || { echo "Missing $tool. Install Node 24, Xcode and Python 3, then retry." >&2; exit 1; }
done
[[ "$(node -p 'Number(process.versions.node.split(".")[0])')" -ge 24 ]] || { echo 'Node 24 or newer is required.' >&2; exit 1; }
xcrun --find swiftc >/dev/null
npm ci --ignore-scripts --no-audit --no-fund
npm run mac
if [[ "${1:-}" != --build-only ]]; then open 'build/macos/SuperDoc Local.app'; fi
