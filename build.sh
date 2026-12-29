#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ $(uname -s) != Darwin ]]; then echo 'macOS with Xcode Command Line Tools required' >&2; exit 1; fi
app="$PWD/build/ChapterBar.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp src/session.js src/state.js src/scrub.js src/combined.js src/update.sh install.sh "$app/Contents/Resources/"
for locale in Resources/*.lproj; do
  for table in Localizable InfoPlist; do
    plutil -lint "$locale/$table.strings" >/dev/null
  done
  cp -R "$locale" "$app/Contents/Resources/"
done
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleIdentifier</key><string>local.touchbarchapters.app</string>
<key>CFBundleName</key><string>ChapterBar</string>
<key>CFBundleDisplayName</key><string>ChapterBar</string>
<key>CFBundleExecutable</key><string>ChapterBar</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>ChapterBar.icns</string>
<key>CFBundleVersion</key><string>118</string>
<key>CFBundleShortVersionString</key><string>0.4.5</string>
<key>LSUIElement</key><true/>
<key>NSAppleEventsUsageDescription</key><string>ChapterBar needs to control Safari to display and control YouTube playback on the Touch Bar.</string>
</dict></plist>
PLIST
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
xcrun swift tools/render-icon.swift assets/chapterbar-heatmap.svg "$tmp/ChapterBar.iconset"
iconutil -c icns "$tmp/ChapterBar.iconset" -o "$app/Contents/Resources/ChapterBar.icns"
test -s "$app/Contents/Resources/ChapterBar.icns"
for target in x86_64-apple-macos10.15 arm64-apple-macos11.0; do
  # Compile each Objective-C unit with ARC. Let the Swift driver link its runtime.
  objects=()
  for source in src/main.m src/status_menu.m src/setup_wizard.m src/safari_transport.m src/timeline.m src/timeline_input.m src/display_modes.m src/platform.m src/update_task.m src/app_update.m src/session_controller.m; do
    object="$tmp/$target-${source##*/}.o"
    xcrun clang -target "$target" -fobjc-arc -fblocks -c "$source" -o "$object"
    objects+=("$object")
  done
  xcrun swiftc -target "$target" -swift-version 5 -O -parse-as-library \
    -framework Cocoa -framework CoreText -framework QuartzCore -framework AVKit -framework ApplicationServices -framework ImageIO \
    src/ClockWave.swift src/ClockView.swift "${objects[@]}" -o "$tmp/$target"
  xcrun clang -target "$target" -Wall -Wextra -Werror src/atomic_swap.c -o "$tmp/swap-$target"
done
xcrun lipo -create "$tmp/x86_64-apple-macos10.15" "$tmp/arm64-apple-macos11.0" -output "$app/Contents/MacOS/ChapterBar"
xcrun lipo -create "$tmp/swap-x86_64-apple-macos10.15" "$tmp/swap-arm64-apple-macos11.0" -output "$app/Contents/MacOS/ChapterBarSwap"
codesign --force --sign - "$app/Contents/MacOS/ChapterBarSwap"
codesign --force --sign - "$app"
echo "$app"
