# ChapterBar

[한국어](README.md) | **English**

[![CI](https://github.com/dltkddnr04/ChapterBar/actions/workflows/ci.yml/badge.svg)](https://github.com/dltkddnr04/ChapterBar/actions/workflows/ci.yml) [![Release](https://img.shields.io/github/v/release/dltkddnr04/ChapterBar)](https://github.com/dltkddnr04/ChapterBar/releases/latest)

A native macOS Touch Bar utility for YouTube in Safari, with chapter navigation, replay heatmaps, and playback controls.

## Install

Download the Universal ZIP from the [latest release](https://github.com/dltkddnr04/ChapterBar/releases/latest), unzip it, and open ChapterBar.

- Requires an Intel or Apple Silicon Mac with a Touch Bar and Safari.
- Enable **Allow JavaScript from Apple Events** in Safari's developer settings.
- If macOS blocks the app, review it in System Settings → Privacy & Security before allowing it.

Tap a chapter to jump to its start, or drag the timeline to seek.

## Build from source

Requires Xcode Command Line Tools.

```sh
bash build.sh
open build/ChapterBar.app
```

Uses private macOS APIs. Distributed builds are ad-hoc signed, not notarized; compatibility may vary by macOS version.
