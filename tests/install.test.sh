#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source ./install.sh
# The short README command executes a completely downloaded script via bash -c.
[[ "$(bash -c "$(cat ./install.sh)" -- --help)" == *"--trust-release"* ]]
! grep -Eq "(/dev/tty|open -a Safari|read -r answer)" ./install.sh
[[ "$(release_tag "$repo/releases/tag/v0.1.29")" == v0.1.29 ]]
! release_tag 'https://example.com/releases/tag/v0.1.29'
! release_tag "$repo/releases/tag/not-a-version"
! release_tag "$repo/releases/tag/nested/v0.1.29"
! release_tag "$repo/releases/tag/v0.1.29?bad=1"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
printf 'test archive\n' >"$tmp/$asset"
(cd "$tmp" && shasum -a 256 "$asset" > SHA256SUMS.txt)
verify_archive "$tmp/$asset" "$tmp/SHA256SUMS.txt"
cp "$tmp/SHA256SUMS.txt" "$tmp/duplicate"
cat "$tmp/SHA256SUMS.txt" >>"$tmp/duplicate"
! verify_archive "$tmp/$asset" "$tmp/duplicate"
printf 'changed archive\n' >>"$tmp/$asset"
! verify_archive "$tmp/$asset" "$tmp/SHA256SUMS.txt"
printf 'PASS: installer release URL and checksum validation\n'
