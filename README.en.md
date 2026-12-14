# ChapterBar Transport Lab

**Experimental branch only. No production release or merge.** Download the Transport Lab Actions artifact, quit the production app, extract and run `ChapterBarTransportLab.app`. It has a separate bundle identifier and no production updater. Do not run both apps simultaneously. Reload YouTube before testing or returning to production. Mode C uses the separate ChapterBar Transport Lab Bridge extension.

<h1 align="center"><img src="assets/chapterbar-heatmap.svg" width="112" height="112" alt="ChapterBar"><br>ChapterBar</h1>

[한국어](README.md) | **English**

[![CI](https://github.com/dltkddnr04/ChapterBar/actions/workflows/ci.yml/badge.svg)](https://github.com/dltkddnr04/ChapterBar/actions/workflows/ci.yml) [![Release](https://img.shields.io/github/v/release/dltkddnr04/ChapterBar)](https://github.com/dltkddnr04/ChapterBar/releases/latest)

A native macOS Touch Bar utility for YouTube in Safari, with chapter navigation, replay heatmaps, and playback controls.

![ChapterBar on a real Touch Bar](assets/touch-bar-preview-v0.1.26.webp)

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

### 0.2.0 live connection (optional)

In Safari Settings → Developer, allow unsigned extensions, then enable **ChapterBar Live Bridge** under Extensions and grant YouTube access. The bridge uses a local WebSocket, not an external server. If it is not connected, the existing Apple Events path remains available. Signed distribution that avoids the developer setting is not yet supported.

### Transport comparison (0.2.4)

Select A (default: completion-triggered Apple Events), B (60 Hz cap while interactive), C (WebSocket with explicitly labeled Apple Events fallback), or D (local rendering without video control) in the menu bar. Repeat the same action for at least five seconds and copy transport metrics. Refresh the page before comparing the extension route. CPU is host-app only; drawRect frequency is not physical display refresh rate.

## Controls

Play a YouTube video in Safari.

- **Tap:** Jump to the beginning of a chapter.
- **Long press:** Seek to the desired playback position. Long-press timing starts at 176.5 ms and adapts to your touch habits.
- **Drag:** Drive YouTube's own progress-bar scrubbing UI, then restore the previous playback state. Dragging the YouTube progress bar also updates the Touch Bar at an adaptive refresh rate.
- **Play button:** Play / pause.

Touch learning retains up to 128 valid contacts from the past seven days. Choose **터치 학습 초기화 (Reset Touch Learning)** in the menu bar to restore the 176.5 ms baseline.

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

### Mode E: combined request

Compare A and E with the same video and Touch Bar scrubbing for at least five seconds. E returns state with every command, and reports combined RTT and total transaction frequency separately. Browser-side interaction still requires detection polling.

### Automatic benchmark (F1–F4)

Pause a loaded YouTube video (>=10 seconds) in an ordinary Safari window, select automatic benchmark in the Lab menu, and keep Safari foreground. Runs the same 120 coordinates per mode without background polling, then copies the full report. Failed raw/compiled probes are explicitly unavailable, not substituted. Restoration of the original paused position is best effort; physical Touch Bar latency is not measured.
