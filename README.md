# ChapterBar

A native macOS Touch Bar utility for YouTube in Safari, with chapter navigation, replay heatmaps, and playback controls.

## Usage

Requires a Mac with a Touch Bar, Safari, and Xcode Command Line Tools. Enable **Allow JavaScript from Apple Events** in Safari's developer settings.

```sh
./build.sh
open build/TouchBarChapters.app
```

Tap a chapter to jump to its start, or drag the timeline to seek.

Uses private macOS APIs; compatibility may vary by macOS version.
