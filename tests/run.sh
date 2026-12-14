#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
node --check src/state.js
node tests/state.test.js
node --check src/scrub.js
node tests/scrub.test.js
node --check src/live_page.js
node tests/combined.test.js
node tests/benchmark-page.test.js
node --check bridge-extension/background.js
node --check bridge-extension/content.js
node tests/live-bridge.test.js
bash -n build.sh
bash -n install.sh
bash tests/install.test.sh
bash -n src/update.sh
bash tests/update.test.sh
for f in tests/*.test.c; do
  cc -std=c11 -Wall -Wextra -Werror "$f" -lm -o "$tmp/test"
  "$tmp/test"
done
if [[ $(uname -s) == Darwin ]]; then
  xcrun clang -fobjc-arc -framework Foundation tests/payload.test.m -o "$tmp/payload"
  "$tmp/payload"
else
  echo 'SKIP: Foundation payload validation test (macOS required)'
fi
