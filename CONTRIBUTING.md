# Contributing to FocusLedger

Thank you for your interest in contributing to FocusLedger!

## Development Setup

### Requirements
- macOS 14 Sonoma or later
- Swift 6.0+ (Swift 6.1+ / Xcode recommended)

### Build & Run
```sh
git clone https://github.com/M3lch1or/FocusLedger.git
cd FocusLedger
swift run FocusLedger
```

### Run Tests
```sh
swift test
```

### Build `.app` Bundle
```sh
./scripts/build-app.sh
open .build/FocusLedger.app
```

> Note: Per `AGENTS.md`, always rebuild `.build/FocusLedger.app` with `./scripts/build-app.sh` after modifying app code and running tests.

## Project Structure

- `Sources/FocusLedgerCore/` — Pure domain models, statistics calculations, color group logic, and JSON storage.
- `Sources/FocusLedger/` — SwiftUI views, `AppModel`, menu bar status item, notifications, and window coordination.
- `Tests/FocusLedgerCoreTests/` & `Tests/FocusLedgerTests/` — Unit and integration tests using Swift Testing.
- `Vendor/` — Vendored offline dependencies (`ColorSelector` and `MaterialColorUtilities`).
- `Packaging/` — `Info.plist`, app iconset (`.icns`), and `ThirdPartyNotices.txt`.
- `scripts/` — Build and release packaging scripts.

## Pull Request Guidelines

1. Keep changes focused and well-scoped.
2. Add or update unit tests in `Tests/` for behavior changes, especially around time boundaries, persistence, and statistics.
3. Ensure `swift test` and `./scripts/build-app.sh` both succeed before opening a PR.
4. Keep third-party license notices in `Packaging/ThirdPartyNotices.txt` accurate if dependencies change.
