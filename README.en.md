<p align="center"><img src="assets/chapterbar-heatmap.svg" width="96" height="96" alt=""></p>

<h1 align="center">ChapterBar</h1>

<p align="center">Browse YouTube chapters and replay heatmaps on your Touch Bar while watching in Safari.</p>

<p align="center"><a href="README.md">한국어</a> · <a href="README.en.md">English</a></p>

[![Timeline with chapter markers and replay heatmap — open demo](assets/timeline.png)](https://dltkddnr04.github.io/ChapterBar/)

<p align="center"><strong><a href="https://dltkddnr04.github.io/ChapterBar/">Try the demo</a>　·　<a href="https://github.com/dltkddnr04/ChapterBar/releases/latest">Download latest</a>　·　<a href="#install">Install</a></strong></p>

<p align="center"><a href="https://github.com/dltkddnr04/ChapterBar/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/dltkddnr04/ChapterBar/actions/workflows/ci.yml/badge.svg"></a> <a href="https://github.com/dltkddnr04/ChapterBar/releases/latest"><img alt="Release" src="https://img.shields.io/github/v/release/dltkddnr04/ChapterBar"></a></p>

Try all three modes in the browser, even without a Touch Bar. Drag either the progress bar or the Touch Bar to see both move together.

## Display modes

Choose **ChapterBar → Display Mode** in the menu bar. ChapterBar remembers your selection across launches.

In Timeline and Standard, white marks what you’ve played. Medium gray shows how far Safari has buffered continuously ahead of the playhead. The rest stays dark gray, even if Safari still holds data from an earlier seek.

The track adapts to each video. When there are no chapter names to show below it, the heatmap grows taller. If the heatmap is also missing, the track sits in the vertical center. Gaps between chapters remain visible whenever their start times are known.

New installations start in Standard. Updates preserve your saved mode.

If you select **Chapters**, ChapterBar uses Standard for Shorts and videos without chapter information. Chapters returns automatically when chapter data becomes available. A manual selection of Timeline stays in effect.

You can play, pause and seek in YouTube Shorts. A heatmap appears only when the current player supplies verified replay data.

### Standard · Default

[![Standard with a large chapter title and clock](assets/wide.png)](https://dltkddnr04.github.io/ChapterBar/)

The current title and time appear in larger type. The timeline resizes as the title changes. Swipe across a long title to read the rest.

### Chapters

[![Chapters with progress on each card](assets/chapter_carousel.png)](https://dltkddnr04.github.io/ChapterBar/)

Swipe to browse chapters and tap a card to jump. Hold a card to expand that chapter, drag to seek within it, then release to return to the cards.

### Timeline

The screenshot above shows the entire video, split into chapters with a replay heatmap. Tap a chapter to jump to its start, or press and hold, then drag to find a specific moment.

<details>
<summary>View Safari playback</summary>

![YouTube in Safari at 19:23](assets/safari-preview.webp)

Example video: [3Blue1Brown — Attention in transformers, step-by-step](https://www.youtube.com/watch?v=eMlx5fFNoYc&t=1163) (19:23).

</details>

## Install

You need **a Mac with a Touch Bar and Safari**. No browser extension or local server is required.

1. [Download the latest ZIP](https://github.com/dltkddnr04/ChapterBar/releases/latest/download/ChapterBar-macOS-universal.zip) and unzip it.
2. Move **ChapterBar** to **Applications** and double-click it.
3. ChapterBar is not notarized by Apple. If macOS cannot verify the developer, proceed only if you trust the official release and are sure it has not been tampered with. Dismiss the warning, go to **System Settings → Privacy & Security**, and scroll down to **Security**. Click **Open Anyway** next to ChapterBar, then **Open**. Stop if macOS reports damage or malware. [Apple’s instructions](https://support.apple.com/en-us/102445)
4. Click the ChapterBar menu bar icon, choose **Settings → Set Up Safari…**, and follow the prompts.

<details>
<summary>Install with Terminal</summary>

Run this command in Terminal only if you trust the release. `--trust-release` allows the installer to remove the quarantine attribute from ChapterBar. [Review the installer](install.sh)

```bash
s=$(curl -fsSL https://dltkddnr04.github.io/ChapterBar/i) && bash -c "$s" -- --trust-release
```

</details>

<details>
<summary>Install a prerelease</summary>

Selects the highest numbered published prerelease for this installation only. The app continues checking for stable updates. The installer blocks downgrades.

```bash
s=$(curl -fsSL https://dltkddnr04.github.io/ChapterBar/i) && bash -c "$s" -- --trust-release --prerelease
```

</details>

### Connect Safari

1. Open the app and follow the setup assistant. To reopen it, choose **ChapterBar → Settings → Set Up Safari…** in the menu bar.
2. In Safari Settings → Developer → Automation, enable **Allow JavaScript from Apple Events**. Older versions use the Develop menu.
3. Allow ChapterBar to control Safari when macOS asks, then play a YouTube video in Safari.

## Playback and settings

- **Playback** — Tap play to pause or resume. Scrubbing restores the previous playback state on release. Seeking in YouTube also moves the Touch Bar.
- **Playback Bar Items** lets you toggle chapter names and the heatmap independently in Timeline and Standard. Your choices persist even when a video lacks those features. The playback bar stays on.
- **Time Display** — Tap the clock in Standard or Chapters to switch all three modes between elapsed and remaining time. You can also choose the format or lock touch switching from the menu bar.
- **Touch learning** — The hold threshold starts at 176.5 ms and adapts using up to 128 touches from the last seven days. Choose **Settings → Reset Touch Learning** to restore the default.
- **Updates → Automatic Updates** — Off by default. When enabled, ChapterBar checks about 20 seconds after launch and every 30 minutes thereafter, then installs while idle.

ChapterBar follows your macOS language preferences and supports English and Korean. If neither is preferred, it uses English. To change only ChapterBar, go to System Settings → General → Language & Region → Applications, add ChapterBar, select a language, and reopen the app.

## Compatibility and troubleshooting

ChapterBar uses private macOS interfaces, so compatibility can vary by system version. Some videos lack chapters or replay heatmaps. Reload YouTube once after upgrading from 0.2.x.

<details>
<summary>Touch Bar not showing</summary>

Check **Enable ChapterBar** in the menu bar. If already checked, turn it off and back on.

</details>

<details>
<summary>Safari connection not working</summary>

ChapterBar menu bar icon → **Settings → Set Up Safari…**.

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

Run `bash tools/profile-clock.sh wide 12` to profile the clock without Safari. The [clock performance report (Korean)](docs/clock-performance.md) covers the v0.3.47 baseline, native numeric transitions and alternative renderers.

Run `bash tools/profile-runtime.sh play 7.2 wide 14 5` to measure the session controller and rendering. The [initial performance report (Korean)](docs/runtime-performance.md) covers session scheduling, Safari communication and large chapter lists.

In v0.4.0, YouTube and Touch Bar scrubbing follow the latest position at display cadence. See [measurements on YouTube (Korean)](docs/scrub-performance.md) for the test setup and limitations.

In v0.4.1, oversized menu rows return to 24 pt. Opening a submenu with the keyboard highlights the first available item. The [interaction report (Korean)](docs/interaction-motion.md) covers menu navigation, clock direction, scrolling inertia and edge recovery.

In v0.4.2, the YouTube progress bar and preview move more smoothly when you scrub from the Touch Bar in a regular Safari window. Short chapters use fractional pixel positions where supported. Releasing your finger commits the final position immediately. See the [Touch Bar and Safari measurements (Korean)](docs/player-scrub-performance.md) for results and initial page load limitations.

In v0.4.3, playback state and input determine when the session wakes next. Chapters reuses the layout of visible titles, and Standard reuses progress bars when the track width is stable. The native digit transitions and scrolling physics are unchanged. See the [rendering and energy analysis (Korean)](docs/performance-0.4.3.md) for comparisons with v0.4.2, including Touch Bar measurements and observations in Low Power Mode.

</details>

<details>
<summary>Update recovery and technical notes</summary>

#### Update recovery and trust

From v0.3.3, the bundled updater atomically exchanges app directories on the same volume and retains the previous app until startup acknowledgement. Interrupted updates may retain a backup under `.chapterbar-update.*`; a stale `.chapterbar-mutation.lock` requires manual recovery after confirming no update is active. Updating from v0.3.2 or earlier initially uses the previous updater. Distribution still trusts GitHub HTTPS and checksums plus ad-hoc signing; Developer ID publisher authentication and notarization are not provided.

The transport validates the document, presentation revision and protocol version. Chapter metadata is omitted only on an exact acknowledged token. Uncatchable updater interruption can leave a lock and staging directory for manual recovery.

#### v0.3.4 stability

Rendering has independent static and dynamic planes. Updates use a kernel file lock and swap journal, recovering verified interrupted transactions on successful startup or the next installation. Legacy ownerless directory locks from v0.3.3 are not removed automatically. The first upgrade from an older version uses that version's updater.

Offline session soak: `bash tools/soak-session.sh 3600` (not a physical Safari/Touch Bar test). Input, rendering, platform, transport and update code are separate modules.

The clock uses the total duration to choose a format (M:SS, MM:SS, H:MM:SS, HH:MM:SS, etc.). The slash and total duration stay in place as the digits change.

In Standard, the left edge of the track follows the chapter title. The right edge adjusts to make room for the minus sign when you switch to remaining time. Chapters uses the same spacing. During scrolling or scrubbing, the clock waits until the gesture and any momentum finish before switching formats, so the controls stay under your finger.

#### Carousel edge fades (v0.3.32)
Each edge independently fades in when content extends beyond its boundary and fades out upon reaching the endpoint. Opacity depends on elapsed time, not scroll distance, and uses the shared `CB_FADE_IN_SECONDS` / `CB_FADE_OUT_SECONDS` (200 ms each). Reversal preserves the current alpha; a fitting strip has no edge fades.

</details>

## License

This repository has no standalone license file. Contact the repository owner about redistribution or reuse.
