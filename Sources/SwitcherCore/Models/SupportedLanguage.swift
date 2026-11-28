import Foundation

/// Supported keyboard layout languages for Switcher.
/// Core trilingual set (EN, RU, HE) plus extensible European/Cyrillic/RTL layouts backed by
/// Carbon `UCKeyTranslate`, macOS `NSSpellChecker`, and Apple `NaturalLanguage`.
public enum SupportedLanguage: String, CaseIterable, Codable, Identifiable, Sendable {
    case english = "en"
    case russian = "ru"
    case hebrew = "he"
    case ukrainian = "uk"
    case arabic = "ar"
    case german = "de"
    case french = "fr"
    case spanish = "es"
    case polish = "pl"

    public var id: String { rawValue }

    /// Default languages enabled for **automatic** layout switching (EN ↔ RU by default;
    /// HE and additional layouts stay in manual cycling unless explicitly enabled for auto-switch).
    public static let defaultAutoSwitchLanguages: [SupportedLanguage] = [.english, .russian]

    /// Core languages always surfaced even before checking installed macOS layouts.
    public static let coreLanguages: [SupportedLanguage] = [.english, .russian, .hebrew]

    /// Short uppercase badge displayed in the macOS menu bar.
    public var badge: String {
        rawValue.uppercased()
    }

    /// Optional country/region flag emoji for quick visual recognition.
    public var flagEmoji: String {
        switch self {
        case .english: return "🇺🇸"
        case .russian: return "🇷🇺"
        case .hebrew: return "🇮🇱"
        case .ukrainian: return "🇺🇦"
        case .arabic: return "🇸🇦"
        case .german: return "🇩🇪"
        case .french: return "🇫🇷"
        case .spanish: return "🇪🇸"
        case .polish: return "🇵🇱"
        }
    }

    /// Formats the language badge optionally prefixed with its flag emoji.
    public func formattedBadge(showFlag: Bool) -> String {
        showFlag ? "\(flagEmoji) \(badge)" : badge
    }

    /// Human-readable display name.
    public var displayName: String {
        switch self {
        case .english: return "English"
        case .russian: return "Russian"
        case .hebrew: return "Hebrew"
        case .ukrainian: return "Ukrainian"
        case .arabic: return "Arabic"
        case .german: return "German"
        case .french: return "French"
        case .spanish: return "Spanish"
        case .polish: return "Polish"
        }
    }

    /// Native script label for quick recognition in UI.
    public var nativeName: String {
        switch self {
        case .english: return "English"
        case .russian: return "Русский"
        case .hebrew: return "עברית"
        case .ukrainian: return "Українська"
        case .arabic: return "العربية"
        case .german: return "Deutsch"
        case .french: return "Français"
        case .spanish: return "Español"
        case .polish: return "Polski"
        }
    }

    /// BCP-47 language code passed to `TISCopyInputSourceForLanguage` and `NSSpellChecker`.
    public var tisLanguageCode: String {
        rawValue
    }

    /// True for scripts without uppercase/lowercase letter distinction where Shift on macOS
    /// produces ASCII/symbols rather than uppercase native letters.
    public var isCaselessScript: Bool {
        self == .hebrew || self == .arabic
    }

    /// Attempts to classify a macOS input source into a `SupportedLanguage`
    /// using its declared language codes and/or input source identifier.
    public static func match(sourceID: String, languageCodes: [String]) -> SupportedLanguage? {
        let lowerCodes = languageCodes.map { $0.lowercased() }
        for code in lowerCodes {
            if code == "ru" || code.hasPrefix("ru-") || code.hasPrefix("ru_") { return .russian }
            if code == "uk" || code.hasPrefix("uk-") || code.hasPrefix("uk_") { return .ukrainian }
            if code == "he" || code == "iw" || code.hasPrefix("he-") || code.hasPrefix("he_") || code.hasPrefix("iw-") { return .hebrew }
            if code == "ar" || code.hasPrefix("ar-") || code.hasPrefix("ar_") { return .arabic }
            if code == "de" || code.hasPrefix("de-") || code.hasPrefix("de_") { return .german }
            if code == "fr" || code.hasPrefix("fr-") || code.hasPrefix("fr_") { return .french }
            if code == "es" || code.hasPrefix("es-") || code.hasPrefix("es_") { return .spanish }
            if code == "pl" || code.hasPrefix("pl-") || code.hasPrefix("pl_") { return .polish }
            if code == "en" || code.hasPrefix("en-") || code.hasPrefix("en_") { return .english }
        }

        let lowerID = sourceID.lowercased()
        if lowerID.contains("russian") { return .russian }
        if lowerID.contains("ukrainian") { return .ukrainian }
        if lowerID.contains("hebrew") { return .hebrew }
        if lowerID.contains("arabic") { return .arabic }
        if lowerID.contains("german") { return .german }
        if lowerID.contains("french") { return .french }
        if lowerID.contains("spanish") { return .spanish }
        if lowerID.contains("polish") { return .polish }
        if lowerID.contains(".us") || lowerID.contains(".abc") || lowerID.contains("british") || lowerID.contains("english") {
            return .english
        }

        return nil
    }

    /// Computes the next language in `available` after `current`, wrapping around.
    public static func nextLanguage(
        after current: SupportedLanguage?,
        in available: [SupportedLanguage]
    ) -> SupportedLanguage? {
        let ordered = available.isEmpty ? Self.coreLanguages : available
        guard !ordered.isEmpty else { return nil }
        guard let current, let index = ordered.firstIndex(of: current) else {
            return ordered.first
        }
        let nextIndex = (index + 1) % ordered.count
        return ordered[nextIndex]
    }
}
