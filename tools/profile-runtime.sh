#!/bin/bash
# The app event loop, native renderers and real session controller, without Apple Events.
set -euo pipefail
cd "$(dirname "$0")/.."
case $(uname -m) in
  arm64) target=arm64-apple-macos11.0 ;;
  x86_64) target=x86_64-apple-macos10.15 ;;
  *) exit 2 ;;
esac
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
root=$PWD
if [[ -n "${RUNTIME_REF:-}" ]]; then
    ref=$(git rev-parse --verify --end-of-options "$RUNTIME_REF^{commit}")
    git archive "$ref" src | tar -x -C "$tmp"
    root=$tmp
fi
flags=(-target "$target" -fobjc-arc -fblocks -I "$root/src")
if grep -q 'startSessionScheduler' "$root/src/app_controller.h"; then flags+=(-DCB_PROFILE_DEADLINES); fi
objects=()
for f in "$root"/src/{main,session_controller,app_update,status_menu,setup_wizard,update_task,timeline,timeline_input,display_modes,platform}.m tools/profile-runtime.m; do
    arg=""
    if [[ $f == */main.m ]]; then arg=-Dmain=CBAppMain; fi
    o="$tmp/${f##*/}.o"
    xcrun clang "${flags[@]}" ${arg:+"$arg"} -c "$f" -o "$o"
    objects+=("$o")
done
xcrun swiftc -target "$target" -swift-version 5 -O -parse-as-library "$root"/src/{ClockWave,ClockView}.swift "${objects[@]}" \
    -framework Cocoa -framework CoreText -framework QuartzCore -framework AVKit -framework ApplicationServices -framework ImageIO -o "$tmp/RuntimeProfile"
if [[ -n "${RUNTIME_OUT:-}" ]]; then
    cp "$tmp/RuntimeProfile" "$RUNTIME_OUT"
else
    "$tmp/RuntimeProfile" "$@"
fi
