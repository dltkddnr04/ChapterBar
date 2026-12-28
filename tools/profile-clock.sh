#!/bin/bash
# Run the actual Timeline with a deterministic 20 Hz playback feed, without Safari.
set -euo pipefail
cd "$(dirname "$0")/.."
usage() {
    echo "usage: $0 [wide|carousel|paused|scrub|mixed] [seconds] [--touch-bar] [--native-clock|--bitmap-clock|--custom-clock|--legacy-clock]" >&2
    echo "Set CLOCK_REF=v0.3.47 to compare a tagged source tree. Default is the working tree." >&2
    exit 2
}
[[ $(uname -s) == Darwin ]] || usage
# Match the deployment target and optimization flags in build.sh.
case $(uname -m) in
    arm64) target=arm64-apple-macos11.0 ;;
    x86_64) target=x86_64-apple-macos10.15 ;;
    *) usage ;;
esac
mode=${1:-wide}
seconds=${2:-30}
case "$mode" in wide|carousel|paused|scrub|mixed) ;; *) usage ;; esac
[[ "$seconds" =~ ^[1-9][0-9]*$ ]] || usage
if (( $# >= 2 )); then shift 2; else set --; fi
for flag in "$@"; do
    case "$flag" in --touch-bar|--native-clock|--bitmap-clock|--custom-clock|--legacy-clock) ;; *) usage ;; esac
done

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
src="$PWD/src"
if [[ -n "${CLOCK_REF:-}" ]]; then
    ref=$(git rev-parse --verify --end-of-options "$CLOCK_REF^{commit}")
    git archive "$ref" src | tar -x -C "$tmp"
    src="$tmp/src"
fi
echo "source=${ref:-working-tree} mode=$mode seconds=$seconds $*" >&2
objects=()
for file in tools/clock-profile.m "$src"/{timeline,timeline_input,display_modes,platform}.m; do
    object="$tmp/${file##*/}.o"
    xcrun clang -target "$target" -fobjc-arc -fblocks -I "$src" -c "$file" -o "$object"
    objects+=("$object")
done
driver=(clang)
if [[ -f "$src/ClockView.swift" ]]; then
    driver=(swiftc -swift-version 5 -O -parse-as-library "$src/ClockWave.swift" "$src/ClockView.swift")
fi
xcrun "${driver[@]}" -target "$target" "${objects[@]}" -framework Cocoa -framework CoreText -framework QuartzCore -framework ImageIO -o "$tmp/ClockProfile"
"$tmp/ClockProfile" "$mode" "$seconds" "$@"
