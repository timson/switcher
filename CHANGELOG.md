# Changelog

All notable changes to **Switcher** are documented in this file.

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
