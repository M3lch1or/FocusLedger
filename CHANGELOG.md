# Changelog

All notable changes to **FocusLedger** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.1.0] - 2026-12-04

### Added
- Native macOS SwiftUI focus timer with custom areas and subprojects (no forced presets).
- Monochrome menu bar status item with live countdown and quick pause/resume/stop controls.
- Post-focus workflow supporting extra focus extensions (`1–240` min presets), rest sessions, and cumulative rest continuation grouped into the same session record.
- Yearly work-time heatmap, daily work/focus/rest breakdown charts, hourly minute-block timeline, and manual session backfill (`⌘N`).
- Configurable daily boundary hour (`00:00–23:00`, default `04:00`) with DST-aware local clock handling.
- Editable color group cards (1 primary + 1–12 supporting colors) with Material Color Utilities harmony generation (`Analogous`, `Warm`, `Cool`), screen/HEX color picker via `ColorSelector`, and 4 built-in starter palettes.
- Local-only JSON persistence (`~/Library/Application Support/FocusLedger/focus-data.json`) with read-failure write guard, coalescing saves, quit flush protection, and active timer recovery across relaunches.
- `.app` packaging script (`scripts/build-app.sh`) and release packaging script (`scripts/package-release.sh`) producing `.dmg`, `.zip`, and SHA-256 checksums.
