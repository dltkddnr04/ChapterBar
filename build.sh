#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ $(uname -s) != Darwin ]]; then echo 'macOS with Xcode Command Line Tools required' >&2; exit 1; fi
app="$PWD/build/ChapterBarTransportLab.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp src/state.js src/scrub.js src/live_page.js src/combined.js src/benchmark_page.js "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.touchbarchapters.transportlab</string>
<key>CFBundleName</key><string>ChapterBar Transport Lab</string>
<key>CFBundleDisplayName</key><string>ChapterBar Transport Lab</string>
<key>CFBundleExecutable</key><string>ChapterBarTransportLab</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>ChapterBar.icns</string>
<key>CFBundleVersion</key><string>57</string>
<key>CFBundleShortVersionString</key><string>0.2.4</string>
<key>LSUIElement</key><true/>
<key>NSAppleEventsUsageDescription</key><string>Read and control the active YouTube video in Safari.</string>
</dict></plist>
PLIST
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
xcrun swift tools/render-icon.swift assets/chapterbar-heatmap.svg "$tmp/ChapterBar.iconset"
iconutil -c icns "$tmp/ChapterBar.iconset" -o "$app/Contents/Resources/ChapterBar.icns"
test -s "$app/Contents/Resources/ChapterBar.icns"
for target in x86_64-apple-macos10.15 arm64-apple-macos11.0; do
  xcrun clang -target "$target" -fobjc-arc -fblocks -framework Cocoa -framework QuartzCore -framework AVKit -framework ApplicationServices -framework Network -framework SafariServices src/main.m src/setup_wizard.m src/live_bridge.m src/transport_benchmark.m -o "$tmp/$target"
done
xcrun lipo -create "$tmp/x86_64-apple-macos10.15" "$tmp/arm64-apple-macos11.0" -output "$app/Contents/MacOS/ChapterBarTransportLab"
# The optional Safari web extension is bundled and signed before the host.
appex="$app/Contents/PlugIns/ChapterBarLiveBridge.appex"
mkdir -p "$appex/Contents/MacOS" "$appex/Contents/Resources"
cp bridge-extension/Info.plist "$appex/Contents/"
cp bridge-extension/manifest.json bridge-extension/background.js bridge-extension/content.js "$appex/Contents/Resources/"
for target in x86_64-apple-macos11.0 arm64-apple-macos11.0; do
  xcrun clang -target "$target" -fobjc-arc -fapplication-extension -Xlinker -e -Xlinker _NSExtensionMain -framework Foundation -framework SafariServices bridge-extension/handler.m -o "$tmp/extension-$target"
done
xcrun lipo -create "$tmp/extension-x86_64-apple-macos11.0" "$tmp/extension-arm64-apple-macos11.0" -output "$appex/Contents/MacOS/ChapterBarLiveBridge"
codesign --force --sign - --entitlements bridge-extension/entitlements.plist "$appex"
codesign --force --sign - "$app"
echo "$app"
