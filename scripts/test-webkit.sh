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

if [[ "${SUPERDOC_LOCAL_WORKSPACE_PROOF:-1}" == "1" && "${SUPERDOC_LOCAL_STRESS:-0}" != "1" ]]; then
    bash scripts/fetch-sparkle.sh
    workspace_app="$root/WorkspaceProof.app"
    mkdir -p "$workspace_app/Contents/MacOS" "$workspace_app/Contents/Resources" "$workspace_app/Contents/Frameworks"
    sed -e 's/SuperDocLocal/WorkspaceProof/g' \
        -e 's/SuperDoc Local/SuperDoc Local Workspace Proof/g' \
        -e 's/dev\.superdoc\.local/dev.superdoc.local.workspace-proof/' \
        Apple/Info.plist > "$workspace_app/Contents/Info.plist"
    cp build/proof-editor/{editor.html,editor-versions.json} Editor/palettes.json Apple/SuperDocMark.webp "$workspace_app/Contents/Resources/"
    cp "fixtures/Review example.docx" "$workspace_app/Contents/Resources/"
    ditto build/vendor/sparkle/Sparkle.framework "$workspace_app/Contents/Frameworks/Sparkle.framework"
    swiftc -parse-as-library -swift-version 6 \
        Apple/FileStore.swift Apple/RecoveryStore.swift Apple/UpdateController.swift \
        Apple/EditorWebView.swift Apple/Appearance.swift Apple/AboutView.swift Apple/WorkspaceView.swift Apple/Workspace.swift Test/WorkspaceProof.swift \
        -F build/vendor/sparkle -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
        -o "$workspace_app/Contents/MacOS/WorkspaceProof"
    "$workspace_app/Contents/MacOS/WorkspaceProof" "$root/workspace-recovered.docx" "$root/workspace-reviewer.docx"
    python3 - "$root/workspace-recovered.docx" "$root/workspace-reviewer.docx" <<'PYCHECK'
import sys, zipfile
from xml.etree import ElementTree as ET
with zipfile.ZipFile(sys.argv[1]) as doc:
    comments = ET.fromstring(doc.read('word/comments.xml'))
    text = ''.join(comments.itertext())
assert 'Comment-only edit proof.' in text
assert 'Unposted crash proof draft' not in text
print('PASS: recovered DOCX includes the posted reply, with no unposted draft.')
w = '{http://schemas.openxmlformats.org/wordprocessingml/2006/main}'
with zipfile.ZipFile(sys.argv[2]) as doc:
    authors = {''.join(node.itertext()): node.get(w + 'author')
        for name, tag in (('word/comments.xml', 'comment'), ('word/document.xml', 'ins'))
        for node in ET.fromstring(doc.read(name)).iter(w + tag)}
    unnamed = [name for name in doc.namelist() if b'Local reviewer' in doc.read(name)]
expected = {'First named reply': 'Avery Quinn', 'Named suggestion': 'Avery Quinn', 'Second named reply': 'Robin Vale'}
assert {text: authors.get(text) for text in expected} == expected, authors
assert not unnamed, unnamed
print('PASS: exported comments and tracked changes carry the chosen reviewer names.')
PYCHECK
fi
