# ChapterBar

[한국어](README.md) | **English**

[![CI](https://github.com/dltkddnr04/ChapterBar/actions/workflows/ci.yml/badge.svg)](https://github.com/dltkddnr04/ChapterBar/actions/workflows/ci.yml) [![Release](https://img.shields.io/github/v/release/dltkddnr04/ChapterBar)](https://github.com/dltkddnr04/ChapterBar/releases/latest)

A native macOS Touch Bar utility for YouTube in Safari, with chapter navigation, replay heatmaps, and playback controls.

![ChapterBar on a real Touch Bar](assets/touch-bar-preview-v0.1.26.webp)

<details>
<summary>View Safari playback</summary>

![YouTube in Safari at 19:23](assets/safari-preview.webp)

Example video: [3Blue1Brown — Attention in transformers, step-by-step](https://www.youtube.com/watch?v=eMlx5fFNoYc) (19:23).

</details>

## Controls

- **Tap (chapter navigation):** Tap a chapter on the timeline to jump to its beginning.
- **Long press / drag (precise seeking):** Hold a position for at least 0.5 seconds or drag along the timeline, then release to seek to that playback position without snapping to chapter boundaries.

## Install

Requires a Mac with a Touch Bar and Safari.

### One-command install and update (recommended)

```bash
( installer=$(mktemp) && trap 'rm -f "$installer"' EXIT && curl -fsSL https://raw.githubusercontent.com/dltkddnr04/ChapterBar/main/install.sh -o "$installer" && bash "$installer" )
```

Downloads the latest official release, verifies SHA-256 and the code signature, stops the old app, replaces it and launches it. Rerun the same command to update. No Homebrew or sudo is required. Installs to `/Applications`, or `~/Applications` for a fresh install when the system folder is not writable.

The app is not notarized. Quarantine removal applies only to ChapterBar and requires explicit consent. Safari developer settings and macOS Automation permission must be approved by the user; the in-app Safari setup wizard guides you on fresh installation. Reopen it from **Safari 연결 설정…** in the menu bar. The wizard never changes Safari preferences.

[Review installer source](install.sh)

### In-app updates

From v0.1.33, choose **업데이트 확인… (Check for Updates)** in the menu bar. Install to a writable `/Applications` or `~/Applications` directory. The app briefly quits and relaunches; Safari settings are not changed. Older versions can first update using the installer above.

### Manual install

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

Grant Automation permission only to trusted apps.

#### If macOS still blocks the app

The app is not notarized, so macOS may block it again after updates. Compare the SHA-256 of the ZIP downloaded from the [official release](https://github.com/dltkddnr04/ChapterBar/releases/latest) with `SHA256SUMS.txt`. Proceed only if you trust the app.

```bash
codesign --verify --deep --strict /Applications/ChapterBar.app &&
xattr -dr com.apple.quarantine /Applications/ChapterBar.app &&
open /Applications/ChapterBar.app
```

Do not proceed if signature verification fails or macOS reports malware. This command removes quarantine only from ChapterBar.

## Build from source

Requires Xcode Command Line Tools.

```sh
bash build.sh
open build/ChapterBar.app
```

Uses private macOS APIs. Distributed builds are ad-hoc signed, not notarized; compatibility may vary by macOS version.
