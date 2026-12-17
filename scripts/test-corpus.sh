#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
result_dir="$(pwd)/build/corpus/$(date -u +%Y%m%dT%H%M%SZ)"
mkdir -p "$result_dir"
for name in 'Lists and footer' 'Merged table' 'Multiple pages' 'Lower page thread'; do
    SUPERDOC_LOCAL_PROOF_FIXTURE="fixtures/$name.docx" \
    SUPERDOC_LOCAL_PROOF_OUTPUT="$result_dir/$name.docx" \
        bash scripts/test-webkit.sh | tee "$result_dir/$name.log"
done
git rev-parse HEAD > "$result_dir/source-commit.txt"
shasum -a 256 fixtures/*.docx "$result_dir"/*.docx > "$result_dir/SHA256SUMS"
printf 'Corpus evidence saved in %s\n' "$result_dir"
