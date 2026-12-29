# Switcher

A lightweight, native macOS 14+ menu bar utility written in Swift (`SwiftUI` + `AppKit` + `CoreGraphics` + `Carbon` + `NaturalLanguage`) that automatically detects and fixes mistyped keyboard layouts across **English (`EN`)**, **Russian (`RU`)**, and **Hebrew (`HE`)** — inspired by Caramba Switcher and Punto Switcher.

---

## Features

- **Menu bar agent** runs quietly in the menu bar (`LSUIElement = true`, no Dock icon) showing your active layout badge (`EN`, `RU`, `HE`), quick one-click switching, Pause/Resume toggle, and an optional live detection inspector.
- **Instant Manual Layout Cycling & Custom Shortcut Recorder:** Intercepts `⌥ Space` (or `Double-Tap Shift`, `⌃ Space`, `⌘ ⇧ Space`, or **any custom recorded shortcut** via the built-in shortcut recorder) via `CGEventTap` — no macOS input-switcher HUD lag and no stray spaces.
- **Optional Floating Micro-HUD:** Sleek, non-focus-stealing frosted pill (`EN → RU`) shown briefly (~420 ms) at top-center or near the mouse cursor whenever your layout switches.
- **On-device detection**
  - Projects physical ANSI keycodes simultaneously across all enabled layouts via Carbon `UCKeyTranslate` (automatically supports **Standard Russian JCUKEN**, **Russian Phonetic**, **Russian PC**, **Standard Hebrew**, **Hebrew QWERTY**, **US / ABC**).
  - Combines curated lexicons, full macOS ~100K+ system dictionaries (`NSSpellChecker`), Apple neural word embeddings (`NLEmbedding`), sliding-context `NLLanguageRecognizer`, and character n-gram scoring.
- **Low False-Alarm Precision:**
  - **Typo Shield:** Damerau-Levenshtein distance-1 protection avoids switching on everyday 1-letter typos (`teh`, `helo`, `recieve`, `привте`).
  - **Identifier protection** preserves words with digits such as `дом2`, `Су-27` and `שלום123`. A recognized English stem can still recover `йцут4` as `qwen4`.
  - **Smart Edge-Case Guards:** Protects domains (`github.com`), filenames (`Package.swift`), slash paths, Shift-typed acronyms (`NASA`, `HTTP`), and laughter (`hahaha`, `חחחחח`), while still catching CapsLock mistypes (`GHBDTN` → `ПРИВЕТ`) and Shift-capitalized Hebrew initials (`Akuo` → `שלום`).
- **Correction and undo**
  - For direct Accessibility edits, Switcher checks the focused field, caret and exact text. New typing, a click or a change of focus can cancel a pending correction.
  - In Herdr, Codex and Firefox, Switcher can send the correction as keystrokes before the original Space reaches the app. Firefox requires an exact match at the caret. Herdr and Codex can expose only a window, so Switcher can also use the uninterrupted word typed in the same app. This method is limited to a single word and skips automatic undo and learning because the editor may not report the final text.
  - Plain Return, Enter and Tab can trigger a direct edit before the original key reaches the app. Modified keys such as Shift+Return pass through unchanged unless assigned to a hotkey. Switcher never replays a submission or Tab, and offers no undo across these actions.
  - After a verified Accessibility correction with a literal separator, press **Backspace** within four seconds or **⌃ ⌥ Z** while the caret is still at the correction. Navigation, shortcuts and further typing invalidate undo.
  - **Convert Last Word / Selection** (`⌘ ⇧ Z`) converts the current word or highlighted text. For a selection you made, the default method can fall back to a Unicode event sent to the target app. The optional paste method temporarily places the conversion on the clipboard and restores the previous contents if the clipboard is unchanged.
- **Per-App Policies & Language Control:**
  - Independent **Manual Cycle** vs. **Auto-Switch** toggles per language (auto-switch defaults to **EN ↔ RU**, keeping **HE** and additional installed macOS layouts — `UK`, `AR`, `DE`, `FR`, `ES`, `PL` — in manual cycling until opted in).
  - 3-mode per-application rules (**Auto-Switch**, **Suspend Auto-Switch**, **Force EN on Focus**) plus **per-app allowed languages** (e.g., Terminals & IDEs force `EN` on focus and exclude Hebrew by default — customizable per app right from the menu bar popover).
  - DevOps/CLI pattern shield (`kubectl`, `terraform`, `kebab-case`, flags, inline Markdown `` `backticks` ``), **Spotlight / Raycast / Alfred / URL bar (`AXSearchField`) Auto-English**, multi-word highlighted text conversion (`⌘ ⇧ Z`), Launch at Login, and optional per-app remembered layout restoration.
- **Dotfiles and CLI**
  - Export and import preferences, app policies and learned rules using `switcher config export [file]` and `switcher config import [file]`. The running app receives the validated snapshot. With sync enabled it also updates `~/.config/switcher/config.json` or the corresponding path under `XDG_CONFIG_HOME`.
  - Run `switcher status --json`, `switcher set en`, `switcher cycle`, `switcher pause`, `switcher toggle` or `switcher doctor`. Pause suspends automatic switching on typing and focus changes. Manual layout controls remain available.

## Privacy and learning

Detection runs locally. **Check for Updates** contacts GitHub when you click it. Switcher skips text capture during macOS Secure Input and in supported password managers. Ordinary apps configured to suspend automatic switching still allow manual conversion.

The **Live Detection Inspector** is off by default. When enabled in Preferences, it retains up to eight committed words in memory, including while the popover is closed. Turning it off, pausing or entering a protected app clears the history. The inspector reports decision time separately from the time needed to verify an edit.

Learning is independent of the inspector. A manual word conversion or undo can save a normalized word and count in local preferences from the first action. Switching back to the original language within five seconds can count as negative feedback. Repeated feedback can create persistent conversion or ignore rules. Preferences also store learned patterns and per-app adjustments. Use **Clear All Learned** in **Dictionary & CLI** to clear local learning. Exported JSON can contain personal words and rules, so review it before sharing.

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

# Run the core and controller tests in both configurations
make test
swift test -c release

# Install a CLI symlink to the local bundle, or specify an installed app
make install-cli
# make install-cli APP_BUNDLE=/Applications/Switcher.app

# Build a universal ZIP and DMG, verify checksums and generate the cask
make dist-universal
./scripts/verify-release.sh
```

### Accessibility Permission Tip (Local Rebuilds)
Ad-hoc code signing (`codesign --sign -`) changes the app's `CDHash` on each rebuild. If macOS keeps showing the Accessibility warning after rebuilding, clear the stale hash and re-enable Switcher once:

```bash
tccutil reset Accessibility com.switcher.app
```

To keep Accessibility permission across all local rebuilds permanently, create a self-signed Code Signing certificate named **`Switcher Dev`** in **Keychain Access → Certificate Assistant → Create a Certificate…** (Type: *Code Signing*). [scripts/bundle-app.sh](scripts/bundle-app.sh) detects and signs with it automatically.

---

## CI/CD & GitHub Releases

[CI](.github/workflows/ci.yml) runs the tests, verifies the packaged signature and compares the standalone, bundled and symlinked CLI versions with `VERSION`.

The [release workflow](.github/workflows/release.yml) checks that the existing `vX.Y.Z` tag matches both `VERSION` and the checked-out commit before building. For a manual run, choose the tagged commit and enter its matching tag or leave the input empty to derive it from `VERSION`.

### Publishing a release

Update `VERSION` and `CHANGELOG.md` and commit the release before tagging it.

```bash
tag="v$(cat VERSION)"
git tag "$tag"
git push origin main "$tag"
```

The workflow builds and verifies a universal app, ZIP and DMG. It publishes the archives, `SHA256SUMS.txt` and a generated `switcher.rb` pinned to the final DMG checksum. Use the published cask to update `packaging/homebrew/switcher.rb` after release.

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
│   ├── package-release.sh
│   └── verify-release.sh
├── Sources/
│   ├── SwitcherCore/        # Core engine (TIS, CGEventTap, WordBuffer, Detector, Apple ML, Corrector, Exclusions)
│   └── Switcher/            # macOS SwiftUI MenuBarExtra & Preferences UI
└── Tests/
    ├── SwitcherCoreTests/   # Detection, input routing, settings and CLI
    └── SwitcherTests/       # Controller tests with simulated editors and layouts
```

## License

MIT — see [LICENSE](LICENSE).
