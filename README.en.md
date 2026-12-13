# ChapterBar

[한국어](README.md) | **English**

[![CI](https://github.com/dltkddnr04/ChapterBar/actions/workflows/ci.yml/badge.svg)](https://github.com/dltkddnr04/ChapterBar/actions/workflows/ci.yml) [![Release](https://img.shields.io/github/v/release/dltkddnr04/ChapterBar)](https://github.com/dltkddnr04/ChapterBar/releases/latest)

A native macOS Touch Bar utility for YouTube in Safari, with chapter navigation, replay heatmaps, and playback controls.

## Install and first-time setup

> [!IMPORTANT]
> Installing the app alone is not enough. Safari must allow JavaScript from Apple Events, and ChapterBar must have macOS Automation permission.

1. Download `ChapterBar-macOS-universal.zip` from the [latest release](https://github.com/dltkddnr04/ChapterBar/releases/latest), unzip it, and move ChapterBar.app to Applications.
2. In Safari → Settings → Advanced, enable **Show features for web developers** (on older Safari versions, enable Show Develop menu in menu bar).
3. In Safari → Settings → Developer → Automation, enable **Allow JavaScript from Apple Events**. On older Safari versions, find the same option in the Develop menu.
4. Launch ChapterBar. If macOS blocks it, verify the source and approve only this app in System Settings → Privacy & Security.
5. Open a regular YouTube video (`www.youtube.com/watch?v=...`) in Safari and keep Safari in the foreground. When macOS asks whether ChapterBar may control Safari, choose **Allow**.

Requires a Mac with a Touch Bar. Chrome and other browsers are not supported. Tap a chapter to jump to its start, or drag the timeline to seek.

### Not working?

- Go to System Settings → Privacy & Security → Automation → ChapterBar and enable Safari (the entry appears after a permission request).
- Check Safari's Apple Events JavaScript setting and the active YouTube video tab.
- Use the ChapterBar menu bar icon to enable or reopen the Touch Bar, then return to Safari.

The Apple Events JavaScript setting applies to Safari as a whole. Only grant Automation permission to trusted apps. You can revoke the permission and disable the setting when no longer using ChapterBar.

[Safari developer settings guide](https://developer.apple.com/documentation/safari-developer-tools/developer-settings)

## Build from source

Requires Xcode Command Line Tools.

```sh
bash build.sh
open build/ChapterBar.app
```

Uses private macOS APIs. Distributed builds are ad-hoc signed, not notarized; compatibility may vary by macOS version.
