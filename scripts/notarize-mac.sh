#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

: "${SUPERDOC_LOCAL_SIGN_IDENTITY:?Set the existing Developer ID Application identity on this Mac}"
: "${SUPERDOC_LOCAL_TEAM_ID:?Set the Team ID verified in the enrolled Apple Developer membership}"
: "${SUPERDOC_LOCAL_BUILD_NUMBER:?Set a monotonically increasing release build number}"
: "${SUPERDOC_LOCAL_UPDATE_FEED:?Set the approved HTTPS update feed}"
: "${SUPERDOC_LOCAL_UPDATE_KEY:?Set the Sparkle EdDSA public key}"
notary_auth=()
if [[ -n "${SUPERDOC_LOCAL_NOTARY_PROFILE:-}" ]]; then
    notary_auth=(--keychain-profile "$SUPERDOC_LOCAL_NOTARY_PROFILE")
else
    : "${SUPERDOC_LOCAL_NOTARY_KEY:?Set a notarytool Keychain profile, or a dedicated API key file}"
    : "${SUPERDOC_LOCAL_NOTARY_KEY_ID:?Set the dedicated API key ID}"
    : "${SUPERDOC_LOCAL_NOTARY_ISSUER:?Set the team API key issuer ID}"
    notary_auth=(--key "$SUPERDOC_LOCAL_NOTARY_KEY" --key-id "$SUPERDOC_LOCAL_NOTARY_KEY_ID" --issuer "$SUPERDOC_LOCAL_NOTARY_ISSUER")
fi
[[ "$SUPERDOC_LOCAL_SIGN_IDENTITY" == "Developer ID Application:"* ]] || {
    echo "A Developer ID Application identity is required." >&2
    exit 1
}
identity_check=(security find-identity -v -p codesigning)
if [[ -n "${SUPERDOC_LOCAL_SIGN_KEYCHAIN:-}" ]]; then
    identity_check+=("$SUPERDOC_LOCAL_SIGN_KEYCHAIN")
fi
"${identity_check[@]}" | grep -F -- "$SUPERDOC_LOCAL_SIGN_IDENTITY" >/dev/null
xcrun notarytool history "${notary_auth[@]}" --output-format json >/dev/null

if [[ $# == 0 ]]; then
    [[ -z "$(git status --porcelain)" ]] || { echo "Use a clean checkout." >&2; exit 1; }
    out="build/releases/$(git rev-parse --short=12 HEAD)-$(date -u +%Y%m%dT%H%M%SZ)"
    mkdir -p "$out/submitted-app"
    git rev-parse HEAD >"$out/source-commit.txt"
    xcodebuild -version >"$out/xcode.txt"
    sw_vers >"$out/macos.txt"
    npm ci --ignore-scripts --no-audit --no-fund
    npm run mac
    # A later build may replace build/macos while Apple processes this one.
    ditto "build/macos/SuperDoc Local.app" "$out/submitted-app/SuperDoc Local.app"
elif [[ $# == 2 && "$1" == --resume && "$2" == build/releases/* && "$2" != *..* ]]; then
    out="$2"
    [[ -f "$out/submission.json" && -f "$out/source-commit.txt" && -f "$out/notary-input.sha256" ]] || {
        echo "Missing saved submission metadata. Do not resubmit an unknown artifact." >&2; exit 1;
    }
else
    echo 'Usage: scripts/notarize-mac.sh [--resume build/releases/SUBMISSION]' >&2; exit 2
fi
app="$out/submitted-app/SuperDoc Local.app"
codesign -d --entitlements :- "$app" >"$out/entitlements.plist" 2>/dev/null
python3 - "$out/entitlements.plist" <<'PYCHECK'
import plistlib, sys
with open(sys.argv[1], "rb") as source:
    values = plistlib.load(source)
assert not values.get("com.apple.security.cs.disable-library-validation"), "Development-only entitlement in release"
PYCHECK
codesign -dvv "$app" >"$out/signing.txt" 2>&1
grep -Fx 'Identifier=dev.superdoc.local' "$out/signing.txt" >/dev/null
grep -Fx "TeamIdentifier=$SUPERDOC_LOCAL_TEAM_ID" "$out/signing.txt" >/dev/null

submission="$out/notary-input.zip"
if [[ $# == 0 ]]; then
    ditto -c -k --keepParent "$app" "$submission"
    shasum -a 256 "$submission" | cut -d' ' -f1 >"$out/notary-input.sha256"
    xcrun notarytool submit "$submission" "${notary_auth[@]}" --output-format json >"$out/submission.json"
fi
[[ "$(shasum -a 256 "$submission" | cut -d' ' -f1)" == "$(cat "$out/notary-input.sha256")" ]] || {
    echo 'Submitted archive changed. Refusing to package it.' >&2; exit 1;
}
submission_id="$(node -e 'process.stdout.write(require(process.argv[1]).id)' "$(pwd)/$out/submission.json")"
xcrun notarytool wait "$submission_id" "${notary_auth[@]}" --output-format json >"$out/notarization.json"
node -e "const r=require(process.argv[1]); if (r.status !== 'Accepted') { console.error(r); process.exit(1); }" "$(pwd)/$out/notarization.json"
xcrun notarytool log "$submission_id" "${notary_auth[@]}" "$out/notarization-log.json"
node -e 'const fs=require("fs"); const log=JSON.parse(fs.readFileSync(process.argv[1])); if(log.sha256!==fs.readFileSync(process.argv[2],"utf8").trim()) throw Error("Apple receipt does not match submitted archive");' "$out/notarization-log.json" "$out/notary-input.sha256"
# Package a fresh extraction of the archive Apple accepted, including on resume.
packaging_dir="$(mktemp -d)"
trap 'rm -rf -- "$packaging_dir"' EXIT
ditto -x -k "$submission" "$packaging_dir"
app="$packaging_dir/SuperDoc Local.app"
xcrun stapler staple "$app"
xcrun stapler validate "$app"
codesign --verify --strict "$app"
spctl --assess --type execute --verbose=4 "$app" 2>"$out/gatekeeper.txt"

archive="$out/SuperDoc Local.zip"
ditto -c -k --keepParent "$app" "$archive"

# Verify the app and stapled ticket after extracting the archive we will share.
verification_dir="$packaging_dir/archive-readback"
mkdir -p "$verification_dir"
ditto -x -k "$archive" "$verification_dir"
extracted_app="$verification_dir/SuperDoc Local.app"
xcrun stapler validate "$extracted_app" >"$out/archive-stapler.txt" 2>&1
codesign --verify --strict "$extracted_app"
spctl --assess --type execute --verbose=4 "$extracted_app" 2>"$out/archive-gatekeeper.txt"

(
    cd "$out"
    shasum -a 256 "SuperDoc Local.zip" > SHA256SUMS
)
printf 'Notarized package: %s\n' "$archive"
