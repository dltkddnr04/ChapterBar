#!/bin/bash
# Offline stress of real reducers and JS fixtures, never installed in the app.
set -euo pipefail
cd "$(dirname "$0")/.."
seconds="${1:-86400}"
[[ "$seconds" =~ ^[1-9][0-9]*$ ]] || { echo "usage: $0 [seconds]" >&2; exit 2; }
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
cc -std=c11 -O1 -g -fsanitize=address,undefined tests/request-state.test.c -o "$tmp/reducer"
start=$(date +%s); runs=0
while (( $(date +%s) - start < seconds )); do
    "$tmp/reducer" >/dev/null
    node tests/scrub.test.js >/dev/null
    node tests/combined.test.js >/dev/null
    node tests/state.test.js >/dev/null
    node tests/safari-focus.test.js >/dev/null
    runs=$((runs+1))
    if (( runs % 100 == 0 )); then echo "completed cycles=$runs elapsed=$(($(date +%s)-start))s"; fi
done
echo "PASS: offline session soak cycles=$runs duration=$(($(date +%s)-start))s"
