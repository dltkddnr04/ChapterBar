#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
node --check src/session.js
node --check src/state.js
node tests/state.test.js
node --check src/scrub.js
node tests/scrub.test.js
node tests/shorts.test.js
node --check src/combined.js
node tests/combined.test.js
node tests/safari-focus.test.js
node tests/release-selection.test.js
bash -n build.sh
bash -n tools/profile-clock.sh
bash -n tools/profile-runtime.sh
node --check tools/profile-state.js
bash -n install.sh
bash tests/install.test.sh
bash -n src/update.sh
bash tests/update.test.sh
bash tests/recovery.test.sh
for f in tests/*.test.c; do
  cc -std=c11 -Wall -Wextra -Werror "$f" -lm -o "$tmp/test"
  "$tmp/test"
done
if [[ $(uname -s) == Darwin ]]; then
  xcrun swiftc src/ClockWave.swift src/ClockView.swift tests/ClockWaveTests.swift -o "$tmp/clock-wave"
  "$tmp/clock-wave"
  "$tmp/clock-wave" --custom-clock
  "$tmp/clock-wave" --bitmap-clock
  probe="$tmp/ChapterBar.app/Contents"
  mkdir -p "$probe/MacOS" "$probe/Resources"
  sed -n '/^<?xml/,/^<\/dict><\/plist>/p' build.sh > "$probe/Info.plist"
  cp -R Resources/*.lproj "$probe/Resources/"
  xcrun clang -fobjc-arc -framework Foundation tests/localization.test.m -o "$probe/MacOS/ChapterBar"
  CB_TEST_LANGUAGE=ko "$probe/MacOS/ChapterBar" -AppleLanguages '(ko-KR,en-US)'
  CB_TEST_LANGUAGE=en "$probe/MacOS/ChapterBar" -AppleLanguages '(en-US,ko-KR)'
  CB_TEST_LANGUAGE=en "$probe/MacOS/ChapterBar" -AppleLanguages '(fr-FR)'
  xcrun clang -fobjc-arc -fblocks -framework Cocoa -framework ApplicationServices \
      tests/setup-layout.test.m src/setup_wizard.m -o "$probe/MacOS/ChapterBar"
  "$probe/MacOS/ChapterBar" -AppleLanguages '(ko-KR,en-US)'
  "$probe/MacOS/ChapterBar" -AppleLanguages '(en-US,ko-KR)'
  xcrun clang -fobjc-arc -framework Foundation -framework ApplicationServices tests/apple-events.test.m -o "$tmp/apple-events"
  "$tmp/apple-events"
  xcrun clang -fobjc-arc -fblocks -framework Cocoa -framework JavaScriptCore -framework ApplicationServices \
      tests/safari-transport.test.m -o "$tmp/safari-transport"
  "$tmp/safari-transport"
  xcrun clang -fobjc-arc -framework Foundation tests/payload.test.m -o "$tmp/payload"
  "$tmp/payload"
  xcrun clang -fobjc-arc -framework Cocoa tests/time-format-layout.test.m -o "$tmp/time-format-layout"
  "$tmp/time-format-layout"
  xcrun clang -fobjc-arc -fblocks -framework Cocoa tests/status-menu.test.m src/status_menu.m -o "$tmp/status-menu"
  "$tmp/status-menu"
  xcrun clang -fobjc-arc -fblocks -framework Cocoa -framework CoreText -framework QuartzCore -framework ImageIO tests/platform.test.m src/platform.m src/timeline.m src/timeline_input.m src/display_modes.m -o "$tmp/platform"
  "$tmp/platform"
  # Exercise runtime Objective-C selector lookup with the real Swift view linked.
  layout_objects=()
  for source in tests/display-modes-layout.test.m src/timeline.m src/timeline_input.m src/display_modes.m; do
    object="$tmp/${source##*/}.o"
    xcrun clang -fobjc-arc -fblocks -c "$source" -o "$object"
    layout_objects+=("$object")
  done
  xcrun swiftc -parse-as-library src/ClockWave.swift src/ClockView.swift "${layout_objects[@]}" \
      -framework Cocoa -framework CoreText -framework QuartzCore -framework ImageIO -o "$tmp/display-modes-layout"
  "$tmp/display-modes-layout"
  "$tmp/display-modes-layout" --legacy-clock
  "$tmp/display-modes-layout" --bitmap-clock
  xcrun clang -fobjc-arc -fblocks -framework Cocoa -framework CoreText -framework QuartzCore -framework ImageIO -framework AVKit -framework ApplicationServices \
      tests/session-scheduler.test.m src/{app_update,session_controller,status_menu,setup_wizard,update_task,platform,timeline,timeline_input,display_modes}.m -o "$tmp/session-scheduler"
  "$tmp/session-scheduler"
  xcrun clang -Wall -Wextra -Werror src/atomic_swap.c -o "$tmp/swap"
  mkdir "$tmp/a" "$tmp/b"
  echo old > "$tmp/a/version"; echo new > "$tmp/b/version"
  "$tmp/swap" "$tmp/a" "$tmp/b"
  [[ "$(cat "$tmp/a/version")" == new && "$(cat "$tmp/b/version")" == old ]]
  "$tmp/swap" "$tmp/a" "$tmp/b"
  [[ "$(cat "$tmp/a/version")" == old && "$(cat "$tmp/b/version")" == new ]]
  echo "PASS: atomic exchange and rollback"
  "$tmp/swap" --hold-lock "$tmp/lock" "$tmp/lock-ready" "$$" &
  lock_pid=$!
  for i in $(seq 1 40); do [[ -f "$tmp/lock-ready" ]] && break; sleep .05; done
  [[ -f "$tmp/lock-ready" ]]
  ! "$tmp/swap" --hold-lock "$tmp/lock" "$tmp/second-ready" "$$"
  kill "$lock_pid"; wait "$lock_pid" || true
  "$tmp/swap" --hold-lock "$tmp/lock" "$tmp/reacquired" "$$" &
  lock_pid=$!
  for i in $(seq 1 40); do [[ -f "$tmp/reacquired" ]] && break; sleep .05; done
  [[ -f "$tmp/reacquired" ]]; kill "$lock_pid"; wait "$lock_pid" || true
  echo "PASS: kernel lock contention and reacquisition after termination"
else
  echo 'SKIP: Foundation payload validation test (macOS required)'
fi
