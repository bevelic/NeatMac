# NeatMac

[简体中文](README.md) | **English**

[![CI](https://github.com/bevelic/NeatMac/actions/workflows/ci.yml/badge.svg)](https://github.com/bevelic/NeatMac/actions/workflows/ci.yml)
[![Release](https://github.com/bevelic/NeatMac/actions/workflows/release.yml/badge.svg)](https://github.com/bevelic/NeatMac/releases)

A native macOS cleaner, uninstaller, and AI photo organizer built with SwiftUI + AppKit — lightweight, fast, and safety-first.

## Key Features

- **Overview, One-Click Smart Scan & Menu Bar Widget**: Live Macintosh HD disk, memory, and CPU telemetry; one-click Smart Scan concurrently audits System Junk, App Leftovers, and Developer Caches for safe cleanup; native popover menu bar widget shows live stats and cumulative reclaimed space.
- **Clean App Uninstaller**: Scans `/Applications` and `~/Applications` with search & sorting; reads code-signed `App Groups` entitlements to locate `~/Library`, `Preferences/ByHost`, `ApplicationRecentDocuments`, vendor nested directories (JetBrains / Adobe / Google), per-user Darwin caches, and `/Library` system items; detects running apps and quits them cleanly before removal.
- **Drop-to-Uninstall**: Drag any `.app` bundle onto the window to inspect its Bundle ID and all associated files immediately.
- **App Trash Monitor**: Runs quietly in the menu bar to detect apps moved to Trash and pops up a native frosted-glass alert to clean up leftover files in one click.
- **App Leftovers Cleaner**: Cross-checks installed apps (including embedded PlugIns / Helpers / XPCServices / LoginItems) and shared SDK allowlists to accurately find orphaned leftovers.
- **System Junk Cleaner**: Categorized scanning of user caches, app & crash logs, and Trash.
- **Developer Cleaner**: Deep cleans Xcode (`DerivedData`, `Archives`, Simulator caches, `DeviceSupport`, `Previews`), Homebrew, Node / npm / Yarn / pnpm / Bun, SwiftPM / CocoaPods / Gradle / Maven / Go / Cargo / pip / uv, AI & Docker caches, plus project-verified Rust `target` and Node `node_modules`.
- **Large Files Finder**: Uses macOS Spotlight indexing for instant discovery of large files across internal or external drives (with multi-core fallback), categorized by video, archive, document, image, and audio.
- **AI Photo Cleaner**:
  - Supports both **Apple Photos Library (including iCloud Photos, loading previews on demand without downloading full originals)** and **Local Folders**, with **Album** and **Date Range** filters.
  - Cleans **Similar Bursts, Screenshots, Blurry Shots, and Large Videos/Screen Recordings**, displaying `LIVE` / `RAW` / `HDR` format badges.
  - Features **Side-by-Side Synchronized Zoom Comparison** and **Keyboard Fast-Review (`←/→`, `C`, `K`)**.
  - Bring your own Vision LLM (**OpenAI-compatible**, **Anthropic Claude**, **Google Gemini**, **MiniMax**, and local offline **Ollama / LM Studio**), with **pre-flight payload & token estimates**, resumable local cache, low-confidence manual guard, and safe deletion to Photos **Recently Deleted** (recoverable for 30 days).
- **Space Lens**: Multi-core directory size explorer with visual usage bars and breadcrumb drill-down.
- **Duplicate Files Finder**: Exact 3-stage matching (size bucketing → 16 KB head/tail hash → streaming SHA-256) with smart selection.
- **Startup Items & Background Agents**: Inspects `~/Library/LaunchAgents`, `/Library/LaunchAgents`, and `/Library/LaunchDaemons`, flags orphaned entries, and lets you enable/disable or remove non-Apple user agents.
- **Settings, Permissions Checkup & Cleanup History**: Live Full Disk Access & Photos permission status cards, Launch at Login (`SMAppService`), instant **Simplified Chinese / English** switching, and persistent cleanup audit logs.
- **In-App Auto-Updater & Safety Guard**: GitHub Releases update checker with in-app download & relaunch; defaults to Move to Trash, requires double confirmation for permanent deletion, prompts for admin privileges only when needed, and hard-protects Apple system files (`com.apple.*`, `/System/*`) and core user data.

## Requirements

- macOS 14.0+ (Apple Silicon / arm64)
- Swift 6.0+ / Xcode 16+

## Build & Run

```bash
# Run unit tests
swift test

# Build and package NeatMac.app (ad-hoc signed by default)
./scripts/build_app.sh release

# Optional: sign with your Apple Development certificate
NEATMAC_SIGN_IDENTITY="Apple Development: Your Name (TEAMID)" ./scripts/build_app.sh release

# Launch the app
open build/NeatMac.app
```

You can also open `Package.swift` directly in Xcode for development and debugging.

## Automated CI & Releases (GitHub Actions)

- **CI**: Runs `swift test` and builds the app on `macos-15` for every push to `main` and pull request.
- **Automated Releases**: Push a `v*` tag (or trigger the `Release` workflow manually) to compile arm64 binaries, package `.dmg` / `.zip` with `SHA-256` checksums, and publish to GitHub Releases:

```bash
git tag v1.3.0
git push origin v1.3.0
```

> If macOS shows an unverified developer warning on first launch for an unnotarized build, run `xattr -cr /Applications/NeatMac.app` or allow it in **System Settings → Privacy & Security**.

## Organization & Developer

- **Organization**: [bevelic](https://github.com/bevelic) (Repository: https://github.com/bevelic/NeatMac)
- **Developer / Maintainer**: [@lvshp](https://github.com/lvshp)

> Note: This project is hosted under the [bevelic](https://github.com/bevelic) organization. The developer ([@lvshp](https://github.com/lvshp)) and the organization are separate entities.

## License

Licensed under the [MIT License](LICENSE).
