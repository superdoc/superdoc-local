#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
archive="build/vendor/Sparkle-2.11.0.tar.xz"
expected="34940e60a4f8a0b1c3bcbb8a6ecc15a0708b55d0b667e9a3bfc732df354bb89e"
mkdir -p build/vendor/sparkle
if [[ ! -f "$archive" ]]; then
    curl --fail --location --silent --show-error --retry 2 \
        https://github.com/sparkle-project/Sparkle/releases/download/2.11.0/Sparkle-2.11.0.tar.xz -o "$archive"
fi
[[ "$(shasum -a 256 "$archive" | cut -d ' ' -f1)" == "$expected" ]] || { echo 'Sparkle checksum mismatch' >&2; exit 1; }
if [[ ! -d build/vendor/sparkle/Sparkle.framework ]]; then
    tar -xf "$archive" -C build/vendor/sparkle
fi
