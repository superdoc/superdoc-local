#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -swift-version 6 Apple/FileStore.swift Test/Files.swift -o build/file-tests
build/file-tests

swiftc -swift-version 6 Apple/RecoveryStore.swift Test/RecoveryProof.swift -o build/recovery-proof
build/recovery-proof
