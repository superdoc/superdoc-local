#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/fetch-sparkle.sh
app="build/macos/SuperDoc Local.app"
[[ -f build/editor/editor.html ]]
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swift scripts/icon.swift "build/macos/Local.iconset"
iconutil -c icns "build/macos/Local.iconset" -o "$app/Contents/Resources/Local.icns"
cp Apple/Info.plist "$app/Contents/Info.plist"
if [[ -n "${SUPERDOC_LOCAL_BUILD_NUMBER:-}" ]]; then
    [[ "$SUPERDOC_LOCAL_BUILD_NUMBER" =~ ^[1-9][0-9]*$ ]] || { echo 'Build number must be a positive integer' >&2; exit 1; }
    /usr/libexec/PlistBuddy -c "Set CFBundleVersion $SUPERDOC_LOCAL_BUILD_NUMBER" "$app/Contents/Info.plist"
fi
cp build/editor/{editor.html,editor-versions.json} Editor/palettes.json Apple/SuperDocMark.webp "$app/Contents/Resources/"
cp "fixtures/Review example.docx" "$app/Contents/Resources/"
mkdir -p "$app/Contents/Frameworks"
ditto build/vendor/sparkle/Sparkle.framework "$app/Contents/Frameworks/Sparkle.framework"
if [[ -n "${SUPERDOC_LOCAL_UPDATE_FEED:-}" || -n "${SUPERDOC_LOCAL_UPDATE_KEY:-}" ]]; then
    python3 - "$app/Contents/Info.plist" <<'PYCONFIG'
import base64, os, plistlib, sys
from urllib.parse import urlparse
feed = os.environ["SUPERDOC_LOCAL_UPDATE_FEED"]
key = os.environ["SUPERDOC_LOCAL_UPDATE_KEY"]
assert urlparse(feed).scheme == "https" and urlparse(feed).hostname
assert len(base64.b64decode(key, validate=True)) == 32
with open(sys.argv[1], "rb") as source:
    info = plistlib.load(source)
info.update(SUFeedURL=feed, SUPublicEDKey=key)
with open(sys.argv[1], "wb") as destination:
    plistlib.dump(info, destination)
PYCONFIG
fi
sdk="$(xcrun --sdk macosx --show-sdk-path)"
for arch in arm64 x86_64; do
    swiftc -sdk "$sdk" -target "$arch-apple-macosx15.0" -swift-version 6 -O \
        Apple/FileStore.swift Apple/RecoveryStore.swift Apple/UpdateController.swift Apple/EditorWebView.swift Apple/Appearance.swift Apple/AboutView.swift Apple/WorkspaceView.swift Apple/Workspace.swift Apple/main.swift -F build/vendor/sparkle -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks -o "build/macos/editor-$arch"
done
lipo -create build/macos/editor-arm64 build/macos/editor-x86_64 -output "$app/Contents/MacOS/SuperDocLocal"
mkdir -p "$app/Contents/Resources/Notices"
cp LICENSE "$app/Contents/Resources/Notices/SuperDoc-Local-AGPL.txt"
cp THIRD_PARTY_NOTICES.md "$app/Contents/Resources/Notices/"
cp node_modules/superdoc/LICENSE "$app/Contents/Resources/Notices/SuperDoc-AGPL.txt"
cp node_modules/fflate/LICENSE "$app/Contents/Resources/Notices/fflate-MIT.txt"
cp node_modules/@tanstack/virtual-core/LICENSE "$app/Contents/Resources/Notices/TanStack-Virtual-MIT.txt"
cp node_modules/@superdoc/docx-engine/{DOCX-ENGINE-LICENSE.md,NOTICE.md} "$app/Contents/Resources/Notices/"
if [[ -d node_modules/@superdoc/docx-engine/THIRD_PARTY_NOTICES ]]; then
    cp -R node_modules/@superdoc/docx-engine/THIRD_PARTY_NOTICES "$app/Contents/Resources/Notices/"
fi
framework="$app/Contents/Frameworks/Sparkle.framework/Versions/B"
signing_args=(--force --sign "${SUPERDOC_LOCAL_SIGN_IDENTITY:--}" --options runtime)
if [[ "${SUPERDOC_LOCAL_SIGN_IDENTITY:--}" != "-" ]]; then
    signing_args+=(--timestamp)
    if [[ -n "${SUPERDOC_LOCAL_SIGN_KEYCHAIN:-}" ]]; then
        signing_args+=(--keychain "$SUPERDOC_LOCAL_SIGN_KEYCHAIN")
    fi
fi
for component in XPCServices/Installer.xpc XPCServices/Downloader.xpc Autoupdate Updater.app; do
    codesign "${signing_args[@]}" --preserve-metadata=entitlements "$framework/$component"
done
codesign "${signing_args[@]}" "$app/Contents/Frameworks/Sparkle.framework"
entitlements="Apple/Sandbox.plist"
if [[ "${SUPERDOC_LOCAL_SIGN_IDENTITY:--}" == "-" ]]; then
    # Sparkle requires development-only library validation relaxation for ad hoc builds.
    entitlements="build/macos/Development.entitlements"
    python3 - "$entitlements" <<'PYENT'
import plistlib, sys
with open("Apple/Sandbox.plist", "rb") as source:
    values = plistlib.load(source)
values["com.apple.security.cs.disable-library-validation"] = True
with open(sys.argv[1], "wb") as destination:
    plistlib.dump(values, destination)
PYENT
fi
codesign "${signing_args[@]}" --entitlements "$entitlements" "$app"
codesign --verify --strict "$app"
printf 'Built %s\n' "$app"
