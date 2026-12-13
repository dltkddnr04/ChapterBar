#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ $(uname -s) != Darwin ]]; then echo 'macOS with Xcode Command Line Tools required' >&2; exit 1; fi
app="$PWD/build/TouchBarChapters.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp src/state.js "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.touchbarchapters.app</string>
<key>CFBundleName</key><string>TouchBarChapters</string>
<key>CFBundleExecutable</key><string>TouchBarChapters</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>19</string>
<key>CFBundleShortVersionString</key><string>0.1.18</string>
<key>LSUIElement</key><true/>
<key>NSAppleEventsUsageDescription</key><string>Read and control the active YouTube video in Safari.</string>
</dict></plist>
PLIST
xcrun clang -fobjc-arc -fblocks -mmacosx-version-min=10.15 -framework Cocoa -framework QuartzCore -framework AVKit src/main.m -o "$app/Contents/MacOS/TouchBarChapters"
codesign --force --sign - "$app"
echo "$app"
