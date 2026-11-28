import Foundation
import Carbon

/// Static ANSI keycode-to-character fallback profiles for offline mapping and deterministic unit tests.
public enum StaticLayoutProfile: String, CaseIterable, Sendable {
    case englishUS
    case russianStandard
    case russianPhonetic
    case hebrewStandard

    public var language: SupportedLanguage {
        switch self {
        case .englishUS: return .english
        case .russianStandard, .russianPhonetic: return .russian
        case .hebrewStandard: return .hebrew
        }
    }

    public static func defaultProfile(for language: SupportedLanguage) -> StaticLayoutProfile {
        switch language {
        case .english, .german, .french, .spanish, .polish:
            return .englishUS
        case .russian, .ukrainian:
            return .russianStandard
        case .hebrew, .arabic:
            return .hebrewStandard
        }
    }

    /// Infers the closest static profile from a macOS Input Source ID (e.g., `com.apple.keylayout.Russian-Phonetic`).
    public static func profile(forSourceID sourceID: String, language: SupportedLanguage) -> StaticLayoutProfile {
        let lower = sourceID.lowercased()
        switch language {
        case .english, .german, .french, .spanish, .polish:
            return .englishUS
        case .russian, .ukrainian:
            return lower.contains("phonetic") ? .russianPhonetic : .russianStandard
        case .hebrew, .arabic:
            return .hebrewStandard
        }
    }

    public func character(forKeyCode keyCode: UInt16, shifted: Bool) -> String? {
        let pair: (String, String)?
        switch self {
        case .englishUS:
            pair = Self.englishUSTable[keyCode]
        case .russianStandard:
            pair = Self.russianStandardTable[keyCode]
        case .russianPhonetic:
            pair = Self.russianPhoneticTable[keyCode]
        case .hebrewStandard:
            pair = Self.hebrewStandardTable[keyCode]
        }
        guard let pair else { return nil }
        return shifted ? pair.1 : pair.0
    }

    // MARK: - Hardware ANSI Keycode Tables (Unshifted, Shifted)

    private static let englishUSTable: [UInt16: (String, String)] = [
        // Row 1 (Q..])
        12: ("q", "Q"), 13: ("w", "W"), 14: ("e", "E"), 15: ("r", "R"), 17: ("t", "T"),
        16: ("y", "Y"), 32: ("u", "U"), 34: ("i", "I"), 31: ("o", "O"), 35: ("p", "P"),
        33: ("[", "{"), 30: ("]", "}"), 42: ("\\", "|"),
        // Row 2 (A..')
        0: ("a", "A"), 1: ("s", "S"), 2: ("d", "D"), 3: ("f", "F"), 5: ("g", "G"),
        4: ("h", "H"), 38: ("j", "J"), 40: ("k", "K"), 37: ("l", "L"), 41: (";", ":"),
        39: ("'", "\""),
        // Row 3 (Z../)
        6: ("z", "Z"), 7: ("x", "X"), 8: ("c", "C"), 9: ("v", "V"), 11: ("b", "B"),
        45: ("n", "N"), 46: ("m", "M"), 43: (",", "<"), 47: (".", ">"), 44: ("/", "?"),
        // Numbers & top row symbols
        50: ("`", "~"), 18: ("1", "!"), 19: ("2", "@"), 20: ("3", "#"), 21: ("4", "$"),
        23: ("5", "%"), 22: ("6", "^"), 26: ("7", "&"), 28: ("8", "*"), 25: ("9", "("),
        29: ("0", ")"), 27: ("-", "_"), 24: ("=", "+")
    ]

    private static let russianStandardTable: [UInt16: (String, String)] = [
        // Row 1 (Q..]) -> ЙЦУКЕНГШЩЗХЪЁ
        12: ("й", "Й"), 13: ("ц", "Ц"), 14: ("у", "У"), 15: ("к", "К"), 17: ("е", "Е"),
        16: ("н", "Н"), 32: ("г", "Г"), 34: ("ш", "Ш"), 31: ("щ", "Щ"), 35: ("з", "З"),
        33: ("х", "Х"), 30: ("ъ", "Ъ"), 42: ("ё", "Ё"),
        // Row 2 (A..') -> ФЫВАПРОЛДЖЭ
        0: ("ф", "Ф"), 1: ("ы", "Ы"), 2: ("в", "В"), 3: ("а", "А"), 5: ("п", "П"),
        4: ("р", "Р"), 38: ("о", "О"), 40: ("л", "Л"), 37: ("д", "Д"), 41: ("ж", "Ж"),
        39: ("э", "Э"),
        // Row 3 (Z../) -> ЯЧСМИТЬБЮ.
        6: ("я", "Я"), 7: ("ч", "Ч"), 8: ("с", "С"), 9: ("м", "М"), 11: ("и", "И"),
        45: ("т", "Т"), 46: ("ь", "Ь"), 43: ("б", "Б"), 47: ("ю", "Ю"), 44: (".", ","),
        // Numbers & top row
        50: ("ё", "Ё"), 18: ("1", "!"), 19: ("2", "\""), 20: ("3", "№"), 21: ("4", ";"),
        23: ("5", "%"), 22: ("6", ":"), 26: ("7", "?"), 28: ("8", "*"), 25: ("9", "("),
        29: ("0", ")"), 27: ("-", "_"), 24: ("=", "+")
    ]

    private static let russianPhoneticTable: [UInt16: (String, String)] = [
        // Row 1 (Q..]) -> ЯШЕРТЫУИОПЮЖЭ
        12: ("я", "Я"), 13: ("ш", "Ш"), 14: ("е", "Е"), 15: ("р", "Р"), 17: ("т", "Т"),
        16: ("ы", "Ы"), 32: ("у", "У"), 34: ("и", "И"), 31: ("о", "О"), 35: ("п", "П"),
        33: ("ю", "Ю"), 30: ("ж", "Ж"), 42: ("э", "Э"),
        // Row 2 (A..') -> АСДФГХЙКЛ;'
        0: ("а", "А"), 1: ("с", "С"), 2: ("д", "Д"), 3: ("ф", "Ф"), 5: ("г", "Г"),
        4: ("х", "Х"), 38: ("й", "Й"), 40: ("к", "К"), 37: ("л", "Л"), 41: (";", ":"),
        39: ("'", "\""),
        // Row 3 (Z../) -> ЗЬЦВБНМ,./
        6: ("з", "З"), 7: ("ь", "Ь"), 8: ("ц", "Ц"), 9: ("в", "В"), 11: ("б", "Б"),
        45: ("н", "Н"), 46: ("м", "М"), 43: (",", "<"), 47: (".", ">"), 44: ("/", "?"),
        // Numbers & top row (on Apple Russian Phonetic, '=' maps to 'ч'/'Ч')
        50: ("ё", "Ё"), 18: ("1", "!"), 19: ("2", "@"), 20: ("3", "#"), 21: ("4", "$"),
        23: ("5", "%"), 22: ("6", "^"), 26: ("7", "&"), 28: ("8", "*"), 25: ("9", "("),
        29: ("0", ")"), 27: ("-", "_"), 24: ("ч", "Ч")
    ]

    private static let hebrewStandardTable: [UInt16: (String, String)] = [
        // Row 1 (Q..]) -> /'קראטוןםפ][
        12: ("/", "Q"), 13: ("'", "W"), 14: ("ק", "E"), 15: ("ר", "R"), 17: ("א", "T"),
        16: ("ט", "Y"), 32: ("ו", "U"), 34: ("ן", "I"), 31: ("ם", "O"), 35: ("פ", "P"),
        33: ("]", "}"), 30: ("[", "{"), 42: ("\\", "|"),
        // Row 2 (A..') -> שדגכעיחלךף,
        0: ("ש", "A"), 1: ("ד", "S"), 2: ("ג", "D"), 3: ("כ", "F"), 5: ("ע", "G"),
        4: ("י", "H"), 38: ("ח", "J"), 40: ("ל", "K"), 37: ("ך", "L"), 41: ("ף", ":"),
        39: (",", "\""),
        // Row 3 (Z../) -> זסבהנמצתץ.
        6: ("ז", "Z"), 7: ("ס", "X"), 8: ("ב", "C"), 9: ("ה", "V"), 11: ("נ", "B"),
        45: ("מ", "N"), 46: ("צ", "M"), 43: ("ת", ">"), 47: ("ץ", "<"), 44: (".", "?"),
        // Numbers & top row
        50: (";", "~"), 18: ("1", "!"), 19: ("2", "@"), 20: ("3", "#"), 21: ("4", "$"),
        23: ("5", "%"), 22: ("6", "^"), 26: ("7", "&"), 28: ("8", "*"), 25: ("9", "("),
        29: ("0", ")"), 27: ("-", "_"), 24: ("=", "+")
    ]
}

/// Source for translating hardware ANSI keycodes into characters for a given target language.
public enum LayoutMappingSource: Sendable {
    /// Live macOS `UCKeyboardLayout` bytes extracted from `kTISPropertyUnicodeKeyLayoutData`.
    case uchrData(Data, fallback: StaticLayoutProfile)
    /// Pure static lookup table (used in unit tests or when `UCKeyboardLayout` is unavailable).
    case staticProfile(StaticLayoutProfile)
}

/// Translates buffered physical keystroke sequences simultaneously into EN, RU, and HE
/// using Carbon `UCKeyTranslate` (primary) with static ANSI lookup fallbacks.
public struct KeycodeLayoutMapper: Sendable {
    private let sources: [SupportedLanguage: LayoutMappingSource]
    private let keyboardType: UInt32

    public init(
        sources: [SupportedLanguage: LayoutMappingSource],
        keyboardType: UInt32 = 40 // ANSI default
    ) {
        self.sources = sources
        self.keyboardType = keyboardType
    }

    /// Creates a deterministic mapper using static ANSI tables (great for unit tests & defaults).
    public static func staticDefault(
        russianProfile: StaticLayoutProfile = .russianStandard
    ) -> KeycodeLayoutMapper {
        KeycodeLayoutMapper(sources: [
            .english: .staticProfile(.englishUS),
            .russian: .staticProfile(russianProfile),
            .hebrew: .staticProfile(.hebrewStandard)
        ])
    }

    /// Projects a sequence of physical `KeystrokeEntry` values into `language`.
    public func project(_ entries: [KeystrokeEntry], to language: SupportedLanguage) -> String {
        let source = sources[language] ?? .staticProfile(StaticLayoutProfile.defaultProfile(for: language))
        var result = ""
        result.reserveCapacity(entries.count)

        for entry in entries {
            if let mapped = translate(entry: entry, using: source, targetLanguage: language) {
                result.append(mapped)
            } else if !entry.character.isEmpty {
                result.append(entry.character)
            }
        }
        return result
    }

    /// Projects `entries` simultaneously into all requested `languages`.
    public func projectAll(
        _ entries: [KeystrokeEntry],
        languages: [SupportedLanguage] = SupportedLanguage.allCases
    ) -> [SupportedLanguage: String] {
        var projected: [SupportedLanguage: String] = [:]
        for lang in languages {
            projected[lang] = project(entries, to: lang)
        }
        return projected
    }

    /// Projects a whole text string (e.g. a user-highlighted multi-word sentence) from `sourceLanguage`
    /// into `targetLanguage` by reverse-mapping each character's physical keycode via the active layout maps.
    public func convertText(
        _ text: String,
        from sourceLanguage: SupportedLanguage,
        to targetLanguage: SupportedLanguage
    ) -> String {
        guard sourceLanguage != targetLanguage, !text.isEmpty else { return text }

        // Build reverse lookup: produced character -> (keyCode, shifted) for `sourceLanguage`.
        let ansiKeyCodes: [UInt16] = [
            0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 13, 14, 15, 16, 17,
            18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32,
            33, 34, 35, 37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 50
        ]
        var reverseMap: [String: (UInt16, Bool)] = [:]
        reverseMap.reserveCapacity(ansiKeyCodes.count * 2)

        for shifted in [false, true] {
            let mods: KeyModifierFlags = shifted ? [.shift] : []
            for code in ansiKeyCodes {
                let probe = KeystrokeEntry(keyCode: code, modifiers: mods, character: "")
                let produced = project([probe], to: sourceLanguage)
                if !produced.isEmpty, reverseMap[produced] == nil {
                    reverseMap[produced] = (code, shifted)
                }
            }
        }

        var output = ""
        output.reserveCapacity(text.count)

        for ch in text {
            let s = String(ch)
            if let (code, shifted) = reverseMap[s] {
                let entry = KeystrokeEntry(keyCode: code, modifiers: shifted ? [.shift] : [], character: s)
                output.append(project([entry], to: targetLanguage))
            } else {
                output.append(ch)
            }
        }
        return output
    }

    // MARK: - Private Translation

    private func translate(
        entry: KeystrokeEntry,
        using source: LayoutMappingSource,
        targetLanguage: SupportedLanguage
    ) -> String? {
        var effectiveModifiers = entry.modifiers
        var shifted = effectiveModifiers.contains(.shift) != effectiveModifiers.contains(.capsLock)

        // Hebrew has no uppercase letters; holding Shift on macOS Standard Hebrew produces uppercase
        // Latin A-Z instead of Hebrew. If the user reflexively capitalizes the first letter of a Hebrew
        // sentence (e.g., "Akuo" for "שלום") or has CapsLock on, map letter keys to unshifted Hebrew.
        if targetLanguage == .hebrew && (effectiveModifiers.contains(.shift) || effectiveModifiers.contains(.capsLock)) {
            if let unshifted = rawTranslate(keyCode: entry.keyCode, modifiers: [], shifted: false, using: source),
               Self.isHebrewLetter(unshifted) {
                effectiveModifiers.remove([.shift, .capsLock])
                shifted = false
            }
        }

        return rawTranslate(keyCode: entry.keyCode, modifiers: effectiveModifiers, shifted: shifted, using: source)
    }

    private func rawTranslate(
        keyCode: UInt16,
        modifiers: KeyModifierFlags,
        shifted: Bool,
        using source: LayoutMappingSource
    ) -> String? {
        switch source {
        case .staticProfile(let profile):
            return profile.character(forKeyCode: keyCode, shifted: shifted)

        case .uchrData(let data, let fallback):
            if let translated = translateWithUCKeyTranslate(
                keyCode: keyCode,
                modifiers: modifiers,
                layoutData: data
            ) {
                return translated
            }
            return fallback.character(forKeyCode: keyCode, shifted: shifted)
        }
    }

    private static func isHebrewLetter(_ s: String) -> Bool {
        guard s.unicodeScalars.count == 1, let v = s.unicodeScalars.first?.value else { return false }
        return v >= 0x05D0 && v <= 0x05EA
    }

    private func translateWithUCKeyTranslate(
        keyCode: UInt16,
        modifiers: KeyModifierFlags,
        layoutData: Data
    ) -> String? {
        guard !layoutData.isEmpty else { return nil }

        // Carbon UCKeyTranslate expects modifier bits shifted right by 8.
        var carbonMods: UInt32 = 0
        if modifiers.contains(.shift) {
            carbonMods |= UInt32(shiftKey >> 8)
        }
        if modifiers.contains(.capsLock) {
            carbonMods |= UInt32(alphaLock >> 8)
        }
        if modifiers.contains(.option) {
            carbonMods |= UInt32(optionKey >> 8)
        }

        var deadKeyState: UInt32 = 0
        var actualLength: Int = 0
        var chars = [UniChar](repeating: 0, count: 4)

        let status: OSStatus = layoutData.withUnsafeBytes { rawBuffer in
            guard let baseAddress = rawBuffer.baseAddress else {
                return OSStatus(paramErr)
            }
            let layoutPtr = baseAddress.assumingMemoryBound(to: UCKeyboardLayout.self)
            return UCKeyTranslate(
                layoutPtr,
                keyCode,
                UInt16(kUCKeyActionDown),
                carbonMods,
                keyboardType,
                OptionBits(kUCKeyTranslateNoDeadKeysBit),
                &deadKeyState,
                chars.count,
                &actualLength,
                &chars
            )
        }

        guard status == noErr, actualLength > 0 else {
            return nil
        }
        return String(utf16CodeUnits: chars, count: actualLength)
    }
}
