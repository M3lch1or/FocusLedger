<div align="center">

<img src="Assets/FocusLedger-AppIcon-v2.png" width="112" height="112" alt="FocusLedger App Icon" />

# FocusLedger

**A native, local-first macOS focus timer and daily work-ledger app.**

[![Release](https://img.shields.io/github/v/release/M3lch1or/FocusLedger?style=flat-square)](https://github.com/M3lch1or/FocusLedger/releases)
[![CI](https://img.shields.io/github/actions/workflow/status/M3lch1or/FocusLedger/ci.yml?style=flat-square&label=CI)](https://github.com/M3lch1or/FocusLedger/actions/workflows/ci.yml)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?style=flat-square&logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?style=flat-square&logo=swift&logoColor=white)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg?style=flat-square)](LICENSE)

**English** · [简体中文](README.zh-CN.md)

</div>

---

FocusLedger (`专注账本`) is a lightweight, offline-only macOS application built with SwiftUI. It combines a flexible focus & break timer with a custom daily boundary ledger, yearly work-time heatmap, and color-harmonized area/project tracking—with all data kept strictly on your Mac.

> **Localization Note:** The current application interface is in **Simplified Chinese (`zh-CN`)**. Contributions adding multi-language localization are warmly welcome.

## Features

### Focus & Break Timer
- **Custom Areas & Subprojects**: Organize your work with custom focus areas and nested subprojects—no rigid built-in categories forced on you.
- **Menu Bar Countdown**: Monochrome native menu bar icon with live countdown and quick pause, resume, or stop controls.
- **Graceful Early Stop**: Pausing, resuming, or stopping early still records your actual elapsed focus time.
- **Post-Focus Extensions**: When a focus goal finishes, choose to start a break, extend focus with customizable `+Preset` options (`1–240` min, sorted ascending), or finish the round. Ending extra focus early preserves goal completion and records `+X min` extra time in the same round.
- **Cumulative Rest Sessions**: Adjust break durations before or after focusing (`1–120` min presets), and continue resting after a break ends—multiple rest intervals accumulate into the same session record without inflating focus round counts.
- **Notifications & State Recovery**: System banner notifications, automatic window presentation on completion, celebratory confetti, and automatic timer recovery across app relaunches.

### Statistics & Daily Ledger
- **Work Time Tracking**: Tracks total work time (`actual focus + recorded rest`) alongside separate focus and rest totals.
- **Natural-Year Heatmap**: Color-graded yearly activity heatmap with total annual work time and interactive date selection.
- **Configurable Day-Start Boundary**: Set the daily rollover hour between `00:00` and `23:00` (defaults to `04:00`) in **Settings**, so late-night sessions still count toward the previous day. DST transitions follow local wall-clock rules consistently across daily, weekly, monthly, and yearly views.
- **Daily Breakdown & Timeline**:
  - Area overview and project detail charts (`大类总览` / `子项细分`) with green-highlighted rest segments.
  - Hourly timeline plotting exact `0–60` minute blocks per hour.
  - Manual session backfill via `⌘N` or the empty-state prompt.

### Color Group Cards & Custom Picker
- **Palette Cards**: Create and edit color cards with 1 primary color and `1–12` supporting colors, starting from 4 built-in palettes (Warm Sun, Ocean Blue, Forest, Wisteria).
- **Harmony Generation**: Automatically generate `Analogous`, `Warm`, or `Cool` supporting colors powered by [Material Color Utilities](https://github.com/material-foundation/material-color-utilities), then fine-tune individually.
- **Flexible Color Picker**: Pick colors from matching area cards, use the full color panel, screen eyedropper, or 3/6-digit HEX input via [ColorSelector](https://github.com/jaywcjlove/ColorSelector). Modifying or deleting cards never mutates existing areas or historical records.

### Local-First Data Safety & Optional WebDAV Sync
- **Zero Telemetry & Offline-First**: All records stay locally in `~/Library/Application Support/FocusLedger/focus-data.json` by default—no forced cloud account or telemetry.
- **Optional WebDAV Sync**: In **Settings → WebDAV 同步**, optionally enable bidirectional merge sync with any HTTPS or local/Tailscale HTTP WebDAV server (such as Jianguoyun, Nextcloud, or Synology NAS). Syncs focus sessions, areas, subprojects, color group cards, timer presets, daily boundary, appearance theme, and chart granularity while keeping active timer state and WebDAV credentials local (`webdav-config.json` saved with `0600` permissions).
- **Corruption & Write Guard**: If reading existing data fails, saving and syncing pause automatically to protect original files; if a write fails on quit, quitting is canceled with a prompt so unsaved progress is not lost.

---

## Installation & Updates

### Option 1: Install via Homebrew Tap (Recommended)

```sh
brew tap M3lch1or/tap
brew install --cask M3lch1or/tap/focusledger
```

> **Notes:**
> - If Homebrew 7+ asks you to trust the third-party tap first, run `brew trust m3lch1or/tap` and then retry `brew install`.
> - Because the app is ad-hoc signed without Apple Developer ID notarization, run `xattr -cr /Applications/FocusLedger.app` (or click **Open Anyway** in **System Settings → Privacy & Security**) if macOS blocks the first launch. (Homebrew 7+ removed the `--no-quarantine` flag.)

Upgrade to future releases:
```sh
brew update && brew upgrade --cask focusledger
```

> Upgrading only replaces `/Applications/FocusLedger.app` and preserves all local data in `~/Library/Application Support/FocusLedger/`. If macOS prompts again after upgrading an ad-hoc signed build, re-run `xattr -cr /Applications/FocusLedger.app`.

### Option 2: Download Prebuilt App

1. Download the latest `.dmg` (or `.zip`) from the [Releases](https://github.com/M3lch1or/FocusLedger/releases) page.
2. Quit FocusLedger if it is already running, then open the `.dmg` and drag **FocusLedger.app** into **Applications** (replacing the old version when updating; your local records are preserved).
3. **First-launch Gatekeeper note**: Because this open-source release is currently ad-hoc signed without a paid Apple Developer ID certificate, macOS may show an *"unidentified developer"* or *"damaged"* warning on first launch. To open it:
   - Run in Terminal:
     ```sh
     xattr -cr /Applications/FocusLedger.app
     ```
   - Or open **System Settings → Privacy & Security** and click **Open Anyway**.

### Option 3: Build from Source

**Requirements:**
- macOS 14 Sonoma or later
- Swift 6.0+ (Swift 6.1+ or full Xcode recommended)

Run directly with Swift Package Manager:
```sh
git clone https://github.com/M3lch1or/FocusLedger.git
cd FocusLedger
swift run FocusLedger
```

Or build the `.app` bundle:
```sh
chmod +x scripts/build-app.sh
./scripts/build-app.sh
open .build/FocusLedger.app
```

To run the test suite:
```sh
swift test
```

---

## Project Structure

```text
FocusLedger/
├── Assets/                  # App icon source assets
├── Packaging/               # Info.plist, .icns icon, ThirdPartyNotices.txt
├── Sources/
│   ├── FocusLedger/         # SwiftUI views, AppModel, status bar, notifications
│   └── FocusLedgerCore/     # Domain models, statistics engine, color groups, storage
├── Tests/
│   ├── FocusLedgerCoreTests/
│   └── FocusLedgerTests/
├── Vendor/                  # Offline vendored ColorSelector & MaterialColorUtilities
├── scripts/
│   ├── build-app.sh         # Builds FocusLedger.app
│   └── package-release.sh   # Builds universal .app, .dmg, .zip, and SHA256SUMS.txt
└── Package.swift
```

---

## Third-Party Notices

Vendored dependencies are included under `Vendor/` to support offline command-line builds. Full license texts are bundled inside the app at `Contents/Resources/ThirdPartyNotices.txt` and in [Packaging/ThirdPartyNotices.txt](Packaging/ThirdPartyNotices.txt):
- [ColorSelector](https://github.com/jaywcjlove/ColorSelector) (`2.3.1`) — MIT License
- [Material Color Utilities](https://github.com/material-foundation/material-color-utilities) (Hct, Utils, Temperature subset) — Apache-2.0 License

## Contributing & Security

- Contributions are welcome! Please read [CONTRIBUTING.md](CONTRIBUTING.md) before opening a pull request.
- See [CHANGELOG.md](CHANGELOG.md) for release history and [SECURITY.md](SECURITY.md) for privacy and vulnerability reporting details.

## License

FocusLedger is open-source software licensed under the [MIT License](LICENSE).
