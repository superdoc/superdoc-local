#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
node scripts/bundle.mjs --proof
root="$(pwd)/build/proof"
app="$root/WebKitProof.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
sed -e 's/SuperDocLocal/WebKitProof/g' \
    -e 's/SuperDoc Local/SuperDoc Local WebKit Proof/g' \
    -e 's/dev\.superdoc\.local/dev.superdoc.local.webkit-proof/' \
    Apple/Info.plist > "$app/Contents/Info.plist"
fixture="${SUPERDOC_LOCAL_PROOF_FIXTURE:-fixtures/Review with image.docx}"
cp build/proof-editor/editor.html "$app/Contents/Resources/"
cp "$fixture" "$app/Contents/Resources/Review with image.docx"
swiftc -swift-version 6 Apple/FileStore.swift Apple/EditorWebView.swift Test/WebKitProof.swift -o "$app/Contents/MacOS/WebKitProof"
destination="${SUPERDOC_LOCAL_PROOF_OUTPUT:-$root/roundtrip-$(date +%s).docx}"
"$app/Contents/MacOS/WebKitProof" "$destination" "$@"
if [[ "${SUPERDOC_LOCAL_STRESS:-0}" != "1" ]]; then
    python3 scripts/check-roundtrip.py "$destination" "$fixture"
elif [[ "${SUPERDOC_LOCAL_PRIVATE_STRESS:-0}" != "1" ]]; then
    python3 scripts/check-stress.py "$destination" "$fixture"
fi
