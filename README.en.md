# ChapterBar

[한국어](README.md) | **English**

[![CI](https://github.com/dltkddnr04/ChapterBar/actions/workflows/ci.yml/badge.svg)](https://github.com/dltkddnr04/ChapterBar/actions/workflows/ci.yml) [![Release](https://img.shields.io/github/v/release/dltkddnr04/ChapterBar)](https://github.com/dltkddnr04/ChapterBar/releases/latest)

A native macOS Touch Bar utility for YouTube in Safari, with chapter navigation, replay heatmaps, and playback controls.

## Install

Requires a Mac with a Touch Bar and Safari.

> [!IMPORTANT]
> Complete the initial setup below for the app to work.

1. [Latest release](https://github.com/dltkddnr04/ChapterBar/releases/latest) → download ZIP → extract → move to Applications
2. Safari → Settings → Advanced → enable **Show features for web developers**
3. Safari → Settings → Developer → Automation → enable **Allow JavaScript from Apple Events**
4. Launch ChapterBar → open a YouTube video in Safari
5. Safari control permission prompt → **Allow**

Older Safari versions: find step 3 in the Develop menu.

### Troubleshooting

- App blocked: System Settings → Privacy & Security → verify the source and allow ChapterBar
- Permission denied: System Settings → Privacy & Security → Automation → ChapterBar → enable Safari
- Touch Bar not showing: menu bar icon → Reopen Touch Bar

Tap a chapter to jump, or drag the timeline to seek. Grant Automation permission only to trusted apps.

## Build from source

Requires Xcode Command Line Tools.

```sh
bash build.sh
open build/ChapterBar.app
```

Uses private macOS APIs. Distributed builds are ad-hoc signed, not notarized; compatibility may vary by macOS version.
