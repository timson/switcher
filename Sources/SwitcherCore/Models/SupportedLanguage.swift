import Foundation

/// Supported keyboard layout languages for Switcher.
public enum SupportedLanguage: String, CaseIterable, Codable, Identifiable, Sendable {
    case english = "en"
    case russian = "ru"
    case hebrew = "he"

    public var id: String { rawValue }

    /// Short uppercase badge displayed in the macOS menu bar.
    public var badge: String {
        switch self {
        case .english: return "EN"
        case .russian: return "RU"
        case .hebrew: return "HE"
        }
    }

    /// Human-readable display name.
    public var displayName: String {
        switch self {
        case .english: return "English"
        case .russian: return "Russian"
        case .hebrew: return "Hebrew"
        }
    }

    /// Native script label for quick recognition in UI.
    public var nativeName: String {
        switch self {
        case .english: return "English"
        case .russian: return "Русский"
        case .hebrew: return "עברית"
        }
    }

    /// BCP-47 language code passed to `TISCopyInputSourceForLanguage`.
    public var tisLanguageCode: String {
        rawValue
    }

    /// Attempts to classify a macOS input source into one of our supported languages
    /// using its declared language codes and/or input source identifier.
    public static func match(sourceID: String, languageCodes: [String]) -> SupportedLanguage? {
        let lowerCodes = languageCodes.map { $0.lowercased() }
        for code in lowerCodes {
            if code == "ru" || code.hasPrefix("ru-") || code.hasPrefix("ru_") {
                return .russian
            }
            if code == "he" || code == "iw" || code.hasPrefix("he-") || code.hasPrefix("he_") || code.hasPrefix("iw-") {
                return .hebrew
            }
            if code == "en" || code.hasPrefix("en-") || code.hasPrefix("en_") {
                return .english
            }
        }

        let lowerID = sourceID.lowercased()
        if lowerID.contains("russian") {
            return .russian
        }
        if lowerID.contains("hebrew") {
            return .hebrew
        }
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
        let ordered = available.isEmpty ? Self.allCases : available
        guard !ordered.isEmpty else { return nil }
        guard let current, let index = ordered.firstIndex(of: current) else {
            return ordered.first
        }
        let nextIndex = (index + 1) % ordered.count
        return ordered[nextIndex]
    }
}
