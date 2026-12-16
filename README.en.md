<h1 align="center"><img src="assets/chapterbar-heatmap.svg" width="112" height="112" alt="ChapterBar"><br>ChapterBar</h1>

[한국어](README.md) | **English**

[![CI](https://github.com/dltkddnr04/ChapterBar/actions/workflows/ci.yml/badge.svg)](https://github.com/dltkddnr04/ChapterBar/actions/workflows/ci.yml) [![Release](https://img.shields.io/github/v/release/dltkddnr04/ChapterBar)](https://github.com/dltkddnr04/ChapterBar/releases/latest)

A native macOS Touch Bar utility for YouTube in Safari, with chapter navigation, replay heatmaps, and playback controls.

ChapterBar follows your macOS language preferences and supports English and Korean. If neither is preferred, it uses English. To change only ChapterBar, go to System Settings → General → Language & Region → Applications, add ChapterBar, select a language, and reopen the app.

**Timeline**

![Timeline](assets/timeline.png)

**Wide**

![Wide](assets/wide.png)

**Chapter Carousel**

![Chapter Carousel](assets/chapter_carousel.png)

<details>
<summary>View Safari playback</summary>

![YouTube in Safari at 19:23](assets/safari-preview.webp)

Example video: [3Blue1Brown — Attention in transformers, step-by-step](https://www.youtube.com/watch?v=eMlx5fFNoYc) (19:23).

</details>

## Install

Requires a Mac with a Touch Bar and Safari.

### Installation command

Paste the following command into Terminal and run it.

```bash
s=$(curl -fsSL https://dltkddnr04.github.io/ChapterBar/i) && bash -c "$s" -- --trust-release
```

Follow the Safari setup wizard when the app opens.

<sub>Run only if you trust the official release. `--trust-release` authorizes quarantine removal for ChapterBar only. [Installer source](install.sh)</sub>

<details>
<summary>Manual installation</summary>

1. Download the ZIP from the [latest release](https://github.com/dltkddnr04/ChapterBar/releases/latest).
2. Extract it and move ChapterBar to Applications.
3. Launch ChapterBar.
4. Select **Safari 연결 설정… (Safari Setup)** from the ChapterBar menu bar icon and follow the instructions.

</details>

### Connection

Only Safari JavaScript from Apple Events and macOS Automation permission are required. No extension, WebSocket or local server. Ordinary windows use raw Apple Events with combined command/state transactions; fullscreen routing retains the existing AppleScript path. Transport is demand-driven and independent of rendering. After upgrading from 0.2.x, reload YouTube once.

## Controls

Play a YouTube video in Safari.

- **Tap:** Jump to the beginning of a chapter.
- **Long press:** Seek to the desired playback position. Long-press timing starts at 176.5 ms and adapts to your touch habits.
- **Drag:** Drive YouTube's own progress-bar scrubbing UI, then restore the previous playback state. Dragging the YouTube progress bar also updates the Touch Bar at an adaptive refresh rate.
- **Play button:** Play / pause.

Touch learning retains up to 128 valid contacts from the past seven days. Choose **터치 학습 초기화 (Reset Touch Learning)** in the menu bar to restore the 176.5 ms baseline.

### Display modes

Select **표시 모드 (Display Mode)** in the ChapterBar menu bar icon. The preference persists across launches.

- **타임라인 (Timeline, default):** the original chapter timeline, heatmap, title and clock.
- **와이드 (Wide):** large chapter title on the left, timeline in the remaining space and large clock on the right. The timeline smoothly resizes as the title changes; long titles fade at the right edge.
- **챕터 캐러셀 (Chapter Carousel):** tap a card to seek, or drag horizontally to browse. Cards fill with playback progress, and the active card slides toward the center without exposing empty edges. When all cards fit, the entire strip is centered and scrolling is disabled. Long-press a card to expand it across the carousel for chapter-local scrubbing; release to commit and return to the strip.

## Troubleshooting

<details>
<summary>Touch Bar not showing</summary>

ChapterBar menu bar icon → **Touch Bar 다시 열기 (Reopen Touch Bar)**.

</details>

<details>
<summary>Safari connection not working</summary>

ChapterBar menu bar icon → **Safari 연결 설정… (Safari Setup)**.

If Automation permission was denied, go to System Settings → Privacy & Security → Automation → ChapterBar and enable Safari.

</details>

<details>
<summary>App launch blocked</summary>

ChapterBar is not Apple-notarized. Verify the official release ZIP against `SHA256SUMS.txt` and allow the app in System Settings → Privacy & Security only if you trust it.

To remove quarantine only from ChapterBar installed in Applications, run:

```bash
codesign --verify --deep --strict /Applications/ChapterBar.app &&
xattr -dr com.apple.quarantine /Applications/ChapterBar.app &&
open /Applications/ChapterBar.app
```

Do not proceed if signature verification fails or macOS reports malware.

</details>

## Development

<details>
<summary>Build from source</summary>

Requires Xcode Command Line Tools.

```bash
bash build.sh
open build/ChapterBar.app
```

Uses private macOS APIs. Compatibility may vary by macOS version.

</details>

### Update recovery and trust

From v0.3.3, the bundled updater atomically exchanges app directories on the same volume and retains the previous app until startup acknowledgement. Interrupted updates may retain a backup under `.chapterbar-update.*`; a stale `.chapterbar-mutation.lock` requires manual recovery after confirming no update is active. Updating from v0.3.2 or earlier initially uses the previous updater. Distribution still trusts GitHub HTTPS and checksums plus ad-hoc signing; Developer ID publisher authentication and notarization are not provided.

The transport validates the document, presentation revision and protocol version. Chapter metadata is omitted only on an exact acknowledged token. Uncatchable updater interruption can leave a lock and staging directory for manual recovery.

### v0.3.4 stability

Rendering has independent static and dynamic planes. Updates use a kernel file lock and swap journal, recovering verified interrupted transactions on successful startup or the next installation. Legacy ownerless directory locks from v0.3.3 are not removed automatically. The first upgrade from an older version uses that version's updater.

Offline session soak: `bash tools/soak-session.sh 3600` (not a physical Safari/Touch Bar test). Input, rendering, platform, transport and update code are separate modules.

The playback clock selects its format from the total duration (M:SS, MM:SS, H:MM:SS, HH:MM:SS, etc.). Elapsed and total fields have matching widths throughout playback; existing title collision and fade behavior is preserved.

### Carousel edge fades (v0.3.32)
Each edge independently fades in when content extends beyond its boundary and fades out upon reaching the endpoint. Opacity depends on elapsed time, not scroll distance, and uses the shared `CB_FADE_IN_SECONDS` / `CB_FADE_OUT_SECONDS` (200 ms each). Reversal preserves the current alpha; a fitting strip has no edge fades.
