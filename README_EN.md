<div align="center">

<img src="docs/assets/app-icon.png" alt="NeatMac App Icon" width="112" height="112" />

<h1>NeatMac</h1>

<p><strong>Native macOS Cleaner, Multi-Ecosystem Package Updater &amp; AI Photo Organizer</strong></p>

<p>
  Pure SwiftUI + AppKit · macOS Liquid Glass Ready · Local-First · Free &amp; Open Source
</p>

<p>
  <a href="README.md">简体中文</a> ·
  <strong>English</strong> ·
  <a href="https://bevelic.com/products/neatmac/">Product Website &amp; Interactive Demo</a> ·
  <a href="https://github.com/bevelic/NeatMac/releases">Download Latest</a> ·
  <a href="https://github.com/bevelic/NeatMac/issues">Issues &amp; Feedback</a>
</p>

<p>
  <a href="https://github.com/bevelic/NeatMac/actions/workflows/ci.yml"><img src="https://github.com/bevelic/NeatMac/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
  <a href="https://github.com/bevelic/NeatMac/actions/workflows/release.yml"><img src="https://github.com/bevelic/NeatMac/actions/workflows/release.yml/badge.svg" alt="Release" /></a>
  <a href="https://github.com/bevelic/NeatMac/releases/latest"><img src="https://img.shields.io/github/v/release/bevelic/NeatMac?label=Release&color=4f46e5" alt="Latest Release" /></a>
  <a href="https://github.com/bevelic/NeatMac/releases"><img src="https://img.shields.io/github/downloads/bevelic/NeatMac/total?label=Downloads&color=0891b2" alt="Total Downloads" /></a>
</p>

<p>
  <img src="https://img.shields.io/badge/macOS-14.0%2B-000000?logo=apple&logoColor=white" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Arch-Apple%20Silicon%20(arm64)-111827?logo=apple&logoColor=white" alt="Apple Silicon" />
  <img src="https://img.shields.io/badge/Swift-6.0%2B-F05138?logo=swift&logoColor=white" alt="Swift 6" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-10b981" alt="MIT License" /></a>
  <a href="https://github.com/bevelic/NeatMac/stargazers"><img src="https://img.shields.io/github/stars/bevelic/NeatMac?style=social" alt="GitHub Stars" /></a>
</p>

</div>

---

> [!TIP]
> Want to explore NeatMac's workflow interactively before downloading? Visit the **[Bevelic Product Showcase](https://bevelic.com/products/neatmac/#nm-mac-showcase)**.
> Looking for AI photo cleanup on iPhone as well? Check out our sister app **[PhotoCleaner for iOS](https://github.com/lvshp/PhotoCleaner)** (SwiftUI + Apple Vision + PhotoKit).

## Design Principles

NeatMac uses native macOS frameworks without Electron or persistent privileged daemons:

| Area | Approach |
| :--- | :--- |
| **Native Performance** | SwiftUI + AppKit native binary with fast startup and multi-core background scanning |
| **macOS Integration** | Supports macOS Liquid Glass surfaces, 4 appearance themes, and 4 banner styles |
| **Safety Boundaries** | Moves items to Trash or Photos Recently Deleted by default; protects Apple & core user paths |
| **Local-First Privacy** | Zero telemetry; `0600` local API keys and offline support via Ollama / LM Studio |
| **Open & Verifiable** | MIT licensed; public GitHub Actions arm64 `.dmg` / `.zip` builds with `SHA-256` checksums |

---

## Core Features

### 1. Overview, Smart Scan & Menu Bar Widget
- Live **Macintosh HD disk, physical RAM, and CPU** metrics.
- **Smart Scan**: Concurrently scans System Junk, App Leftovers, and Developer Caches for review and cleanup.
- **Menu Bar Widget**: Live metrics, cumulative reclaimed space, and quick scan trigger.

### 2. App Uninstaller & Trash Monitor
- Scans `/Applications` and `~/Applications` with search and sorting by **size, name, or install date (newest / oldest)**.
- Reads code-signed `App Groups` entitlements to locate `~/Library`, `Preferences/ByHost`, `ApplicationRecentDocuments`, vendor nested directories (JetBrains / Adobe / Google), per-user Darwin caches, and `/Library` system items.
- **Drop-to-Uninstall**: Drag any `.app` onto the window to inspect its Bundle ID and associated files.
- **App Trash Monitor**: Watches for apps moved to Trash and prompts to clean up remaining associated files.

### 3. Multi-Ecosystem Package Updates (11 Ecosystems)
Check and update installed macOS apps and CLI packages with ecosystem filtering, search, **batch upgrades with cancel**, and **per-version ignore lists**.

<details>
<summary><strong>Supported ecosystems and handling details</strong></summary>

| Ecosystem | Scope | Handling Details |
| :--- | :--- | :--- |
| **Homebrew** | macOS Cask desktop apps & CLI formulae | Prompts native macOS password dialog on demand for privileged Casks; force-cleans orphan Cask records |
| **npm / pnpm / Yarn / Bun** | Global JavaScript / Node.js packages | Detects nvm / Homebrew / user paths and queries the npm registry |
| **pip / uv / Poetry / Conda** | Global Python packages, uv tools & envs | Handles Homebrew Python PEP 668 (`--break-system-packages` fallback on demand) |
| **Cargo** | Global Rust CLI binaries | Concurrently checks latest stable versions on crates.io |
| **RubyGems** | Global Ruby gems | Prefers user-space Ruby (Homebrew Ruby / rbenv / asdf / mise / rvm) and auto-falls back to `--user-install --no-document` to prevent `Gem::FilePermissionError` |

</details>

### 4. AI Photo Cleaner (Apple Vision + Bring Your Own Vision LLM)
- **Dual Sources**: Supports both **Apple Photos Library (including iCloud Photos — loads previews on demand without downloading full originals)** and **Local Folders**, with album, date range, similarity, and time-window filters.
- **5 Dedicated Subpages**:
  - **Similar Shots** · **Screenshots** · **Blurry Photos** · **Large Videos** · **Ignored (dedicated subpage with `96×96` original-aspect thumbnail strips, expandable previews, and one-click restore)**.
- **Full Aspect-Ratio Thumbnails**: Every grid and list thumbnail renders with `.scaledToFit()` so portraits and landscapes are never cropped; clearly badges `LIVE`, `RAW`, `HDR`, and video duration.
- **Large Multi-Photo Compare (Side-by-Side & 2×2 Grid)**:
  - Single-click photos in a group to select **2–4 photos** (`Compare #1–#4` badges) and open a large screen-adaptive comparison workspace;
  - Displays side-by-side for 2 photos and a **2×2 grid** for 3–4 photos, combining **global synced zoom** with **per-photo independent zoom (`-/+`, double-click 2.5×, and independent panning)**.
- **Full-Screen Lightbox & Native Video Playback**:
  - Double-click or click the expand icon for full-res inspection with **`← / →` keyboard navigation** and a clickable bottom filmstrip;
  - Built-in native `AVKit.VideoPlayer` plays local and iCloud videos smoothly and pauses automatically on navigation/dismiss.
- **Quick Vision Model Switcher**: Switch configured models directly from the top-right dropdown with automatic cache re-attachment, pre-flight payload & token estimates, and low-confidence (`< 5 pt` margin) manual review guards.

<details>
<summary><strong>View supported Vision LLM protocols & keyboard shortcuts</strong></summary>

#### Supported Vision LLM Protocols
- **OpenAI-Compatible** (OpenAI, Qwen, Zhipu GLM, SiliconFlow, OpenRouter, or any compatible gateway)
- **Anthropic Claude Native** (including MiniMax Anthropic-compatible endpoints & thinking blocks)
- **Google Gemini Native**
- **Local Offline Models** (Ollama & LM Studio — zero cloud upload, zero API cost)
- Features **one-click model list discovery**, **3 upload resolution tiers (768px / 1280px / Original)**, and **provider-specific Thinking Effort adaptation**.

#### Keyboard Shortcuts
| Shortcut | Action |
| :---: | :--- |
| `←` / `→` | Step to previous / next similar group, or previous / next item inside the full-screen lightbox |
| `C` | Open large side-by-side / 2×2 multi-photo compare for selected 2–4 photos |
| `K` | Keep the recommended best photo and mark others in the group for cleanup |
| `Esc` | Close lightbox or comparison sheet |

</details>

### 5. Space Lens (Interactive Donut Pie Chart), Large Files & Exact Duplicates
- **Space Lens**: Defaults to a smooth animated **interactive Donut Pie Chart** alongside a list mode toggle; hovering or clicking any slice bidirectionally highlights and scrolls the corresponding directory card, and clicking folders drills down seamlessly.
- **Duplicate Files Finder**: 3-stage exact verification (**size bucketing → 16 KB head/tail fast hash → full streaming SHA-256**) with smart selection to keep the oldest or newest copy.
- **Large Files Cleaner**: Uses macOS Spotlight (`MDQuery`) for near-instant search with automatic multi-core fallback for unindexed external drives, filterable by category.
- **Unified Quick Folder Picker**: Shared dropdown across Duplicates, Large Files, and Space Lens (defaulting to Home `~`) for one-click access to **Home, Downloads, Desktop, Documents, Pictures, Movies, Music, iCloud Drive, External Drives**, or any custom folder.

### 6. System Junk, Developer Cleaner, Orphan Leftovers & Startup Items
- **Orphan Leftovers**: Cross-checks all installed apps (including embedded PlugIns, Helpers, XPCServices, LoginItems, standalone helpers, and Input Methods) and shared SDK allowlists to isolate genuine leftovers.
- **Developer Cleaner**: Cleans Xcode (`DerivedData`, `Archives`, Simulators, `DeviceSupport`, `Previews`), Homebrew, Node / npm / Yarn / pnpm / Bun, SwiftPM / CocoaPods / Gradle / Maven / Go / Cargo / pip / uv, AI & Docker caches, plus project-verified `node_modules` and Rust `target` directories.
- **Startup Items Audit**: Inspects user and system `LaunchAgents` / `LaunchDaemons`, flags broken orphans, and lets you enable, disable, or remove non-Apple user agents.

### 7. Utilities: Pure Paste, Keep Awake & Liquid Glass Menu Bar
- **Pure Paste**: Automatically strips rich text styling when copying, with three hyperlink modes (**Plain Text**, **Keep Clean Links**, **Convert to Markdown**). Includes invisible character removal, line/whitespace cleanup, code indentation protection, redirect unwrapping, URL tracking parameter removal, custom find-replace/regex rules, and built-in protection for password managers, files/images, and spreadsheet/design composite payloads.
- **Keep Awake**: Native IOKit power-assertion manager to prevent Mac sleep, dimming, or screensaver with quick duration presets, custom slider, allow-display-sleep mode, lid-closed support, power/low-battery automation, and app-triggered keep-awake rules.
- **Liquid Glass Menu Bar & One-Click Memory Free**: Minimalist Liquid Glass popover with color-coded Refresh/Quit icons, a broom icon for passwordless inactive memory reclamation, icon-only single-row controls with instant hover hints, and subtle spring hover/press animations.

### 8. Settings: 4 Themes, Exclusions & Permission Checkup
- Organized into **Appearance**, **General**, **Exclusions**, **Permissions**, **History**, and **NeatMac Pro** tabs.
- **4 Curated Themes**: **Midnight Dark**, **Pure Light**, **Aurora Glass**, and **Dawn Ivory**, plus custom accent color and Liquid Glass toggle.
- **4 Notification Styles**: **Liquid Glow**, **Tinted Pill**, **Elevated Card**, and **Minimal** with configurable silent auto-dismiss (`2s / 3s / 5s / 8s`, default 3s, pauses on hover).
- **Permissions Checkup**: Auto-refreshes when returning from System Settings, deep-links straight to the Full Disk Access subpane with **Fix & Open**, reveals the app in Finder, and offers one-click **Relaunch**.

---

## Architecture

NeatMac is structured as a clean **two-target Swift Package**, decoupling pure core logic and unit tests from SwiftUI presentation:

```mermaid
graph TB
    subgraph UI["NeatMac (SwiftUI + AppKit App Target)"]
        App[NeatMacApp & MenuBarExtra]
        Views[15 Feature Views + Unified Native Controls]
        Theme[NeatTheme · 4 Themes · Liquid Glass]
        State["AppState (@Observable @MainActor)"]
        App --> Views
        Views <--> State
        Theme -.Environment.-> Views
    end

    subgraph Core["NeatMacCore (Pure Swift Library Target)"]
        Scanners[Scanning Engines<br/>AppDiscovery / Leftover / SystemJunk / Dev / LargeFile / Duplicate / SpaceExplorer / StartupItems]
        Photo[AI Photo Engine<br/>PhotoSourceService / PhotoSimilarityEngine / PhotoImageLoader / PhotoVisionLLMClient]
        Pkg[Package Updates<br/>PackageUpdateManager · 11 Ecosystems]
        Safety[Safety, Utilities & Persistence<br/>SafetyPolicy / DeletionEngine / ExclusionStore / PurePaste / KeepAwake / SystemPermissionsService / UpdateChecker]
    end

    State --> Scanners
    State --> Photo
    State --> Pkg
    State --> Safety

    subgraph macOS["macOS Native Frameworks"]
        FW[Vision · PhotoKit · AVKit · IOKit · Spotlight MDQuery · ServiceManagement · AppKit]
    end

    Scanners --> FW
    Photo --> FW
    Safety --> FW
```

<details>
<summary><strong>View project directory layout</strong></summary>

```text
NeatMac/
├── Package.swift                        # Swift 6 Package manifest (NeatMac + NeatMacCore + Tests)
├── Resources/                           # Info.plist, NeatMac.entitlements, AppIcon.icns
├── scripts/build_app.sh                 # Local / CI .app bundle build & signing script
├── .github/
│   ├── workflows/                       # ci.yml (push/PR tests) & release.yml (tag releases)
│   └── release-notes/                   # Structured per-version release notes
├── Sources/
│   ├── NeatMac/                         # SwiftUI views, AppState, NeatTheme & shared controls
│   └── NeatMacCore/                     # Core scanners, safety policy, package updater & AI photo engine
└── Tests/NeatMacCoreTests/              # 43 Swift Testing unit tests across 5 suites
```

</details>

---

## Privacy & Security

> [!IMPORTANT]
> NeatMac is strictly **Local-First** and follows the **Principle of Least Privilege**. It collects zero analytics, file inventories, or telemetry.

1. **Reversible by Default**: File cleanups move items to Trash; Apple Photos deletions move items to **Recently Deleted** (30-day recovery synced with iCloud). Permanent deletion requires explicit double confirmation.
2. **Hard-Coded Safety Policy**: `SafetyPolicy` protects Apple system components (`com.apple.*`, `/System/*`, `/usr/*`) and core user directories (Desktop, Documents, Keychain, Mail, Safari, etc.), alongside customizable path and Bundle ID exclusions.
3. **On-Demand Admin Authorization**: Never runs a persistent root daemon; triggers native macOS administrator prompts only when explicitly removing protected system leftovers or upgrading privileged Homebrew Casks.
4. **Isolated Local API Keys**: Vision LLM keys are stored locally with `0600` owner-only permissions and sent directly to your configured provider endpoint — or stay 100% offline with Ollama / LM Studio.
5. **Reproducible Public Builds**: Releases are built cleanly on GitHub Actions (`macos-15`) and published with `SHA-256` checksums.

---

## Performance Engineering

- **Pure SwiftUI + Swift 6 Concurrency**: No WebView/Electron memory bloat; heavy disk walks and hashing run off the main thread for smooth 60/120fps UI responsiveness.
- **Spotlight Indexing with Concurrent Fallback**: Large Files scans leverage macOS Spotlight (`MDQuery`) for instant results and automatically fall back to multi-core traversal on unindexed external drives.
- **3-Stage Streaming SHA-256**: Size bucketing eliminates ~99% of unique files before any file reads, followed by 16 KB head/tail fast hashing and streaming SHA-256 only on true candidates.
- **Non-Blocking iCloud Asset Loading**: Async PhotoKit requests with bounded timeouts and `withTaskCancellationHandler` prevent stalled iCloud downloads from blocking scans or UI navigation.
- **Face-Priority Vision Sharpness**: Combines Apple Vision feature-print clustering with face-ROI Laplacian sharpness scoring and persistent local caching to minimize redundant AI API calls.

---

## Installation & Build

### Option 1: Download Prebuilt Release (Recommended)

Download the latest `NeatMac-vX.Y.Z-arm64.dmg` from **[GitHub Releases](https://github.com/bevelic/NeatMac/releases/latest)** and drag `NeatMac.app` into `/Applications`. Future updates can be installed directly in-app.

> [!NOTE]
> Open-source builds are currently ad-hoc signed without Apple notarization. If macOS blocks the first launch, clear the quarantine attribute in Terminal:
> ```bash
> xattr -cr /Applications/NeatMac.app
> ```
> After updating an unnotarized build, if Full Disk Access appears enabled in System Settings but inactive in NeatMac, open **Settings → Permissions** and click **Reset Stale Entry** to clear the previous signature record and re-enable cleanly.

### Option 2: Build from Source

**Requirements**: macOS 14.0+ (Apple Silicon / arm64), Swift 6.0+ / Xcode 16+.

```bash
# Clone the repository
git clone https://github.com/bevelic/NeatMac.git
cd NeatMac

# Run all 32 unit tests
swift test

# Build & bundle NeatMac.app (ad-hoc signed by default)
./scripts/build_app.sh release

# Optional: Sign with your own Apple Developer certificate (preserves TCC permissions across updates)
NEATMAC_SIGN_IDENTITY="Apple Development: Your Name (TEAMID)" ./scripts/build_app.sh release

# Launch the app
open build/NeatMac.app
```

You can also open `Package.swift` directly in Xcode for development and debugging.

---

## Organization, Developer & Links

- **Organization**: [Bevelic](https://github.com/bevelic) · [Official Product Page](https://bevelic.com/products/neatmac/)
- **Developer / Maintainer**: [@lvshp](https://github.com/lvshp)
- **Sister Project**: [PhotoCleaner for iOS](https://github.com/lvshp/PhotoCleaner) (AI similar photo organizer for iPhone)

> [!NOTE]
> This repository is hosted under the [bevelic](https://github.com/bevelic) organization. The individual developer ([@lvshp](https://github.com/lvshp)) and the hosting organization are separate entities.

### Contributing

Bug reports, feature requests, and leftover-matching rules are welcome via [Issues](https://github.com/bevelic/NeatMac/issues) and [Pull Requests](https://github.com/bevelic/NeatMac/pulls). Please ensure `swift test` passes before opening a PR.

---

## Star History

<a href="https://www.star-history.com/#bevelic/NeatMac&Date">
 <picture>
   <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=bevelic/NeatMac&type=Date&theme=dark" />
   <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/svg?repos=bevelic/NeatMac&type=Date&theme=light" />
   <img alt="Star History Chart" src="https://api.star-history.com/svg?repos=bevelic/NeatMac&type=Date" />
 </picture>
</a>

---

## License

Licensed under the [MIT License](LICENSE).
