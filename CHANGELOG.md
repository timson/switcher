# Changelog

All notable changes to **Switcher** are documented in this file.

## [0.8.0] - 2026-11-28

### Added
- **Trailing Punctuation Preservation & Ambiguity Guard:** Mistyped words with trailing punctuation like `ghbdtn,` now cleanly rewrite to `привет,` (preserving the `,` instead of mapping it to `б`), while genuinely ambiguous tails like `levf.` (`думаю` vs. `дума.`) are skipped for manual decision.
- **Text-Caret Floating Micro-HUD (`AXBoundsForRangeAttribute`):** Anchors the brief `EN → RU` pill directly above the active text caret (falling back to Top Center in custom-rendered canvases like VS Code) and dismisses immediately as soon as you start typing.
- **Modifier-Only & Direct Left/Right Language Hotkeys (`ModifierTriggerDetector`):** Supports Windows-style modifier chords (`⌃ ⇧`, `⌘ ⇧`, `⌥ ⇧`), single-tap **Right `⌥` / Left `⌥`** to convert the last word, and direct **Left = EN / Right = Secondary** modifier keys (`⌘`, `⌥`, or `⇧`).
- **Hardcoded Password Manager Protection:** `Apple Passwords`, `Keychain Access`, `1Password`, `Bitwarden`, `KeePassXC`, `Dashlane`, `Enpass`, and `LastPass` are unconditionally excluded from auto-switching.
- **Brand Dictionary, Double-Capital Fix & Friendly "Always Convert":** Built-in brand/product lexicon (`GitHub`, `ChatGPT`, `Telegram`, `iPhone`, etc.), optional `ПРивет` → `Привет` / `HEllo` → `Hello` fixer (`DoubleCapitalFixer`), and target-word **Always Convert** entry in Preferences.
- **On-Demand GitHub Update Checker & Homebrew Cask Formula:** Manual *Check for Updates…* button in Preferences and ready-to-publish Cask definition at `packaging/homebrew/switcher.rb`.

## [0.7.0] - 2026-11-28

### Added
- **Custom Keyboard Shortcut Recorder (`CustomShortcut` + `ShortcutRecorderController`):** Record any arbitrary key combination (including `F1–F20` or any `⌘`/`⌥`/`⌃` combo) for **Cycle Layout**, **Convert Last Word**, and **Undo Auto-Switch** directly in Preferences, persisted to `UserDefaults` and `~/.config/switcher/config.json`.
- **Floating Micro-HUD (`MicroHUDController`):** Optional sleek, non-focus-stealing frosted-glass pill (`EN → RU`) shown briefly (~420 ms) on layout switches, configurable between **Top Center** and **Near Mouse Cursor** with a live **Preview** button in Preferences.
- **Native App Icon & Optional Language Flags:** Added minimalist macOS app icon (`assets/AppIcon-1024.png` → `AppIcon.icns`) and an optional toggle to display country flags (`🇺🇸 EN`, `🇷🇺 RU`, `🇮🇱 HE`, etc.) across the menu bar, HUD, and Preferences.
- **Polished 5-Tab Preferences Window:** Redesigned Settings with a native macOS sidebar (*General*, *Languages*, *Shortcuts*, *Apps*, *Dictionary & CLI*).

## [0.6.0] - 2026-11-28

### Added
- **Spotlight, Raycast, Alfred & URL/Search Bar Auto-English (`FocusContextInspector`):** Uses zero-polling Accessibility element inspection (`AXUIElementCreateSystemWide`, `AXSearchField`, browser address/omnibox hints, and launcher overlay PIDs) to automatically switch to `EN` and suspend auto-switching inside launchers and URL/search fields.
- **Dotfiles Config Sync (`DotfilesConfigStore`):** Portable JSON export/import & optional live auto-sync at `~/.config/switcher/config.json` (respects `XDG_CONFIG_HOME`) covering settings, per-app policies, and personal learned dictionary.
- **Built-In CLI Mode (`SwitcherCLI`):** Invoke `Switcher` directly as a CLI (`make install-cli` → `switcher`): `switcher status [--json]`, `switcher set <lang>`, `switcher cycle`, `switcher pause | resume | toggle`, `switcher doctor`, and `switcher config path | export | import` with live DistributedNotification IPC to the running menu bar app.

## [0.5.0] - 2026-11-28

### Added
- **Separate Manual Cycle vs. Auto-Switch Languages:** Per-language `Cycle` and `Auto` toggles in Preferences. Auto-switch now defaults to **English ↔ Russian** only, keeping Hebrew (and additional layouts) in manual cycling unless opted in.
- **Extensible Multi-Language Support:** Automatically surfaces additional macOS layouts once enabled in Keyboard Settings (**Ukrainian `UK`**, **Arabic `AR`**, **German `DE`**, **French `FR`**, **Spanish `ES`**, **Polish `PL`**) backed by `UCKeyTranslate`, `NSSpellChecker`, and `NLLanguageRecognizer`.
- **Per-Application Policies (Mode + Allowed Languages):** Each app now supports **Auto-Switch**, **Suspend Auto-Switch**, or **Force EN on Focus** plus per-app allowed language chips (default Terminals & IDEs force `EN` on focus and disallow Hebrew, fully editable in the menu bar popover and Preferences).
- **DevOps & Programmer Shield:** Expanded CLI/SRE tool whitelist (`kubectl`, `helm`, `terraform`, `ansible`, `systemctl`, `jq`, `rg`, `psql`, `nginx`, etc.), `kebab-case` / `key=value` / `ns::sym` / CLI flag guards, and inline Markdown backtick (`` `...` ``) awareness.
- **Multi-Word Selected Text Conversion:** Highlighting a mistyped sentence and pressing `⌘ ⇧ Z` reads the selection via Accessibility (`kAXSelectedTextAttribute`) and converts the whole selection across layouts.
- **Launch at Login:** Native macOS `SMAppService.mainApp` toggle in Preferences.

## [0.4.0] - 2026-11-28

### Added
- **On-Device Apple AI & System Dictionary Fusion (`AppleLinguisticOracle`):** Combines macOS full `NSSpellChecker` dictionaries (~100K+ words for EN, RU, HE) with LRU caching, Apple's in-process 300-dim `NLEmbedding`, and sliding-context `NLLanguageRecognizer` (< 1 ms, 100% offline).
- **Typo Shield:** Damerau-Levenshtein distance-1 check prevents false-alarm layout flips on everyday 1-letter typos (`teh`, `helo`, `recieve`, `привте`).
- **Edge-Case Protection:** Guards domains (`github.com`), filenames (`Package.swift`), slash paths, Shift-typed ALL-CAPS acronyms (`NASA`, `NATO`), and laughter/mash (`hahaha`, `חחחחח`, `ахаха`), while still catching CapsLock mistypes (`GHBDTN` → `ПРИВЕТ`) and Shift-capitalized Hebrew initials (`Akuo` → `שלום`).
- **Contextual Momentum & Adaptive Personal Learning:** Same-language sentence inertia, two-word mistype continuity, automatic promotion to a persistent Never-Switch dictionary after 2 undos, and learned auto-switch rules after 2 manual conversions.
- **Per-App Layout Memory & Sound Cue:** Optional per-application keyboard layout recall and subtle auto-correction sound feedback.
- **Release & CI/CD Tooling:** `Makefile`, Universal binary (`arm64` + `x86_64`) `.zip`/`.dmg` packaging script with SHA-256 checksums, and GitHub Actions CI + Release workflows.

## [0.3.0] - 2026-11-28

### Added
- **Retroactive Last-Word Correction (`RetroactiveCorrector`):** Automatically erases mistyped words, switches layout, injects converted characters (Direct Unicode Events or Clipboard-Preserving Paste fallback), and replays swallowed boundary keys (`Space`, `Return`, `Tab`, punctuation).
- **Manual "Convert Last Word" Hotkey:** Default `⌘ ⇧ Z` (plus `⌥ ⇧ Space` and `F15 / Pause-Break`) works mid-word or right after a boundary and cycles across enabled languages.
- **Quick Undo:** Immediate `Backspace` undo (within 4s) or `⌃ ⌥ Z` reverts the last auto-correction and ignores the word for the session.
- **App Exclusion List (`AppExclusionManager`):** Suspends auto-switching inside Terminals & IDEs (`Terminal`, `iTerm2`, `Warp`, `kitty`, `WezTerm`, `Ghostty`, `VS Code`, `Cursor`, `Xcode`, `JetBrains IDEs`) with one-click popover toggle.

## [0.2.0] - 2026-11-28

### Added
- **Simultaneous Multi-Layout Projection (`KeycodeLayoutMapper`):** Carbon `UCKeyTranslate` against live `kTISPropertyUnicodeKeyLayoutData` (adapting automatically to Standard Russian, Russian Phonetic, Russian PC, Standard Hebrew, Hebrew QWERTY) with static ANSI fallbacks.
- **Offline Language Detector:** Curated EN/RU/HE dictionaries, developer token whitelist, character bigram/trigram log-likelihood scorer, Hebrew sofit & Russian phonotactic rules, and live Detection Inspector in the menu bar popover.

## [0.1.0] - 2026-11-28

### Added
- Initial macOS 14+ menu bar agent (`LSUIElement = true`, no Dock icon) showing active layout badge (`EN` / `RU` / `HE`).
- Reliable Carbon TIS input source discovery, live change notifications, and instant layout switching.
- Configurable global layout-cycle hotkey (`⌥ Space`, `Double-Tap Shift`, `⌃ Space`, `⌘ ⇧ Space`) via `CGEventTap` (`kCGHeadInsertEventTap`).
- Ephemeral in-memory word buffer (`WordBuffer`), Accessibility onboarding/polling (`AXIsProcessTrustedWithOptions`), and strict Secure Input isolation (`IsSecureEventInputEnabled()`).
