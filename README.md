# Switcher

A lightweight, native macOS 14+ menu bar utility written in Swift (`SwiftUI` + `AppKit` + `CoreGraphics` + `Carbon` + `NaturalLanguage`) that automatically detects and fixes mistyped keyboard layouts across **English (`EN`)**, **Russian (`RU`)**, and **Hebrew (`HE`)** — inspired by Caramba Switcher and Punto Switcher.

---

## Features

- **Zero-Lag Menu Bar Agent:** Runs quietly in the menu bar (`LSUIElement = true`, no Dock icon) showing your active layout badge (`EN`, `RU`, `HE`), quick one-click switching, Pause/Resume toggle, and a live detection inspector.
- **Instant Manual Layout Cycling & Custom Shortcut Recorder:** Intercepts `⌥ Space` (or `Double-Tap Shift`, `⌃ Space`, `⌘ ⇧ Space`, or **any custom recorded shortcut** via the built-in shortcut recorder) via `CGEventTap` — no macOS input-switcher HUD lag and no stray spaces.
- **Optional Floating Micro-HUD:** Sleek, non-focus-stealing frosted pill (`EN → RU`) shown briefly (~420 ms) at top-center or near the mouse cursor whenever your layout switches.
- **Hybrid Offline On-Device Detection (< 1 ms):**
  - Projects physical ANSI keycodes simultaneously across all enabled layouts via Carbon `UCKeyTranslate` (automatically supports **Standard Russian JCUKEN**, **Russian Phonetic**, **Russian PC**, **Standard Hebrew**, **Hebrew QWERTY**, **US / ABC**).
  - Combines curated lexicons, full macOS ~100K+ system dictionaries (`NSSpellChecker`), Apple neural word embeddings (`NLEmbedding`), sliding-context `NLLanguageRecognizer`, and character n-gram scoring.
- **Low False-Alarm Precision:**
  - **Typo Shield:** Damerau-Levenshtein distance-1 protection avoids switching on everyday 1-letter typos (`teh`, `helo`, `recieve`, `привте`).
  - **Smart Edge-Case Guards:** Protects domains (`github.com`), filenames (`Package.swift`), slash paths, Shift-typed acronyms (`NASA`, `HTTP`), and laughter (`hahaha`, `חחחחח`), while still catching CapsLock mistypes (`GHBDTN` → `ПРИВЕТ`) and Shift-capitalized Hebrew initials (`Akuo` → `שלום`).
- **Retroactive Last-Word Correction & Quick Undo:**
  - Automatically replaces mistyped words on `Space`, `Return` (before sending in chat apps!), `Tab`, or punctuation, and supports manual **Convert Last Word** (`⌘ ⇧ Z`) even for 1–2 letter words.
  - Press **`Backspace`** immediately after an auto-correction (or **`⌃ ⌥ Z`**) to revert and ignore the word. Undoing a word twice permanently learns never to switch it; manually converting a word twice teaches Switcher to auto-convert it.
- **Per-App Policies & Language Control:**
  - Independent **Manual Cycle** vs. **Auto-Switch** toggles per language (auto-switch defaults to **EN ↔ RU**, keeping **HE** and additional installed macOS layouts — `UK`, `AR`, `DE`, `FR`, `ES`, `PL` — in manual cycling until opted in).
  - 3-mode per-application rules (**Auto-Switch**, **Suspend Auto-Switch**, **Force EN on Focus**) plus **per-app allowed languages** (e.g., Terminals & IDEs force `EN` on focus and exclude Hebrew by default — customizable per app right from the menu bar popover).
  - DevOps/CLI pattern shield (`kubectl`, `terraform`, `kebab-case`, flags, inline Markdown `` `backticks` ``), **Spotlight / Raycast / Alfred / URL bar (`AXSearchField`) Auto-English**, multi-word highlighted text conversion (`⌘ ⇧ Z`), Launch at Login, and optional per-app remembered layout restoration.
- **Dotfiles & CLI Integration:**
  - Export/import & auto-sync all preferences, per-app policies, and personal dictionary to `~/.config/switcher/config.json` (respects `XDG_CONFIG_HOME`).
  - Built-in CLI (`make install-cli`) for SketchyBar, Raycast scripts, Hammerspoon, and tmux: `switcher status --json`, `switcher set en`, `switcher cycle`, `switcher pause`, `switcher doctor`, `switcher config export|import`.
- **Privacy First:**
  - 100% offline — zero network requests, zero telemetry, zero keystroke logging to disk.
  - Password boxes and Secure Input fields (`IsSecureEventInputEnabled()`) are strictly ignored and immediately wipe the in-memory buffer.

---

## Default Keyboard Shortcuts

| Action | Default Shortcut | Configurable Options |
|---|---|---|
| Cycle Layout (`EN` → `RU` → `HE`) | `⌥ Space` | `⌥ Space`, `⇧ ⇧`, `⌃ ⇧`, `⌘ ⇧`, `⌥ ⇧`, `⌃ Space`, `⌘ ⇧ Space`, Custom Recorder, Off |
| Direct Left / Right Language Keys | Off | `Left ⌘ = EN / Right ⌘ = Secondary`, `Left/Right ⌥`, `Left/Right ⇧`, Off |
| Convert Last Word / Selection | `⌘ ⇧ Z` | `⌘ ⇧ Z`, `Right ⌥`, `Left ⌥`, `⌥ ⇧ Space`, `Pause / Break (F15)`, Custom Recorder, Off |
| Undo Last Auto-Switch | Immediate `Backspace` or `⌃ ⌥ Z` | `⌃ ⌥ Z`, `⌘ ⌥ Z`, Custom Recorder, Off |

---

## Requirements

- **macOS 14.0+** (Sonoma, Sequoia, Tahoe, Golden Gate — Apple Silicon & Intel Universal)
- **Swift 6.0+** (Xcode or Command Line Tools) to build from source
- **Accessibility Permission** (**System Settings → Privacy & Security → Accessibility**) so `CGEventTap` can observe hotkeys and perform retroactive text correction

---

## Build & Run From Source

```bash
# Build & launch local Switcher.app (debug)
make app
open build/Switcher.app

# Build optimized release app bundle
make release
open build/Switcher.app

# Run all unit tests
make test

# Build release ZIP + DMG + SHA256SUMS in dist/
make dist
```

### Accessibility Permission Tip (Local Rebuilds)
Ad-hoc code signing (`codesign --sign -`) changes the app's `CDHash` on each rebuild. If macOS keeps showing the Accessibility warning after rebuilding, clear the stale hash and re-enable Switcher once:

```bash
tccutil reset Accessibility com.switcher.app
```

To keep Accessibility permission across all local rebuilds permanently, create a self-signed Code Signing certificate named **`Switcher Dev`** in **Keychain Access → Certificate Assistant → Create a Certificate…** (Type: *Code Signing*). [scripts/bundle-app.sh](scripts/bundle-app.sh) detects and signs with it automatically.

---

## CI/CD & GitHub Releases

This repository includes two GitHub Actions workflows:

- **CI (`.github/workflows/ci.yml`):** Runs `swift build`, `swift test`, and release `.app` packaging on every push to `main` and pull request.
- **Release (`.github/workflows/release.yml`):** Triggered automatically on version tags (`v*`) or manually via *Run workflow*. It builds a **Universal binary (`arm64` + `x86_64`)**, packages `Switcher-<version>-macos-universal.zip`, `Switcher-<version>-macos-universal.dmg`, and `SHA256SUMS.txt`, and publishes a GitHub Release.

### Publishing a Release

```bash
# Update VERSION and CHANGELOG.md, commit, then tag:
git tag v0.4.0
git push origin main --tags
```

### Optional: Apple Developer ID Signing & Notarization in CI
By default, GitHub Releases are ad-hoc signed. To enable full Apple Developer ID signing and notarization automatically in `.github/workflows/release.yml`, add these repository secrets:

| Secret | Description |
|---|---|
| `DEVELOPER_ID_CERT_P12` | Base64-encoded `.p12` Developer ID Application certificate |
| `DEVELOPER_ID_CERT_PASSWORD` | Password for the `.p12` certificate |
| `APPLE_SIGNING_IDENTITY` | Signing identity (e.g. `Developer ID Application: Your Name (TEAMID)`) |
| `APPLE_NOTARY_APPLE_ID` | Apple ID email for `notarytool` |
| `APPLE_NOTARY_TEAM_ID` | 10-character Apple Developer Team ID |
| `APPLE_NOTARY_PASSWORD` | App-specific password for `notarytool` |

---

## Project Structure

```text
switcher/
├── Package.swift
├── Makefile
├── VERSION
├── CHANGELOG.md
├── .github/workflows/
│   ├── ci.yml
│   └── release.yml
├── scripts/
│   ├── bundle-app.sh
│   └── package-release.sh
├── Sources/
│   ├── SwitcherCore/        # Core engine (TIS, CGEventTap, WordBuffer, Detector, Apple ML, Corrector, Exclusions)
│   └── Switcher/            # macOS SwiftUI MenuBarExtra & Preferences UI
└── Tests/
    └── SwitcherCoreTests/   # Swift Testing unit & integration suites
```

## License

MIT — see [LICENSE](LICENSE).
