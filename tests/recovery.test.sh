#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source ./install.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
# Deterministic filesystem-only recovery test; no real app or process touched.
recovery_bundle_version(){ [[ -d "$1" && ! -L "$1" && -f "$1/version" ]] && cat "$1/version"; }
pgrep(){ return 1; }
swap(){
    mv "$1" "$tmp/holding"; mv "$2" "$1"; mv "$tmp/holding" "$2"
}
app="$tmp/ChapterBar.app"
stage="$tmp/.chapterbar-update.test"
fixture(){ mkdir -p "$app" "$stage/unpacked/ChapterBar.app"; printf '0.3.3\n0.3.4\n' > "$stage/transaction"; printf '%s\n' "$1" > "$app/version"; printf '%s\n' "$2" > "$stage/unpacked/ChapterBar.app/version"; }
fixture 0.3.4 0.3.3
recover_transactions "$app" swap "" ""
[[ "$(cat "$app/version")" == 0.3.3 && ! -e "$stage" ]]
fixture 0.3.3 0.3.4
recover_transactions "$app" swap "" ""
[[ "$(cat "$app/version")" == 0.3.3 && ! -e "$stage" ]]
fixture 0.3.4 0.3.3
recover_transactions "$app" swap 0.3.4 ""
[[ "$(cat "$app/version")" == 0.3.4 && -d "$stage" ]]
printf '0.3.4\n123\n' > "$stage/ready"
recover_transactions "$app" swap "" ""
[[ "$(cat "$app/version")" == 0.3.3 && ! -e "$stage" ]]
fixture 0.3.4 0.3.3
write_commit "$stage" 0.3.4
recover_transactions "$app" swap "" ""
[[ "$(cat "$app/version")" == 0.3.4 && ! -e "$stage" ]]
fixture 0.3.4 9.9.9
recover_transactions "$app" swap "" ""
[[ -d "$stage" && "$(cat "$app/version")" == 0.3.4 ]]
printf 'PASS: interrupted exchange, acknowledged startup and unknown backup preservation\n'
