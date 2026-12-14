#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="$PWD/build/TouchDurationLab.app"
mkdir -p "$app/Contents/MacOS"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.chapterbar.touchdurationlab</string>
<key>CFBundleName</key><string>TouchDurationLab</string>
<key>CFBundleExecutable</key><string>TouchDurationLab</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for arch in x86_64-apple-macos10.15 arm64-apple-macos11.0; do
  xcrun clang -target "$arch" -fobjc-arc -fblocks -framework Cocoa -framework QuartzCore main.m -o "$tmp/$arch"
done
xcrun lipo -create "$tmp/x86_64-apple-macos10.15" "$tmp/arm64-apple-macos11.0" -output "$app/Contents/MacOS/TouchDurationLab"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
xcrun lipo "$app/Contents/MacOS/TouchDurationLab" -verify_arch x86_64 arm64
ditto -c -k --sequesterRsrc --keepParent "$app" "$PWD/build/TouchDurationLab.zip"
echo "$app"
