import Foundation

/// Detects and fixes accidental double-capitalization at the start of a word (e.g., `ПРивет` -> `Привет`,
/// `HEllo` -> `Hello`, `СПасибо` -> `Спасибо`) caused by releasing Shift one keystroke late.
/// Skips ALL-CAPS acronyms (`USA`, `API`), mixed-case code identifiers (`NSApp`, `CGEvent`), and brand words (`iPhone`, `GitHub`).
public enum DoubleCapitalFixer {
    /// Returns the corrected string (e.g. `"Привет"`) if `word` has an unambiguous accidental double capital,
    /// or `nil` if `word` should be left untouched.
    public static func fixIfNeeded(_ word: String) -> String? {
        let chars = Array(word)
        guard chars.count >= 3 else { return nil }

        // First two characters must be cased uppercase letters; third must be lowercase.
        guard isUppercaseLetter(chars[0]),
              isUppercaseLetter(chars[1]),
              isLowercaseLetter(chars[2]) else {
            return nil
        }

        // All remaining characters (from index 2 onward) must be lowercase letters or trailing punctuation
        // (so PascalCase / acronyms like `CGEvent`, `NSWindow`, `HTTPServer`, `iOS` are NEVER touched).
        for ch in chars.dropFirst(2) {
            if isUppercaseLetter(ch) {
                return nil
            }
        }

        // Never alter known technical prefixes/tokens or brands.
        let lower = word.lowercased()
        if LanguageLexicons.englishTechnicalWhitelist.contains(lower) || LanguageLexicons.brandWords.contains(lower) {
            return nil
        }

        // Convert only the second character to lowercase, preserving the first capital and the rest verbatim.
        var fixed = String(chars[0])
        fixed.append(String(chars[1]).lowercased())
        fixed.append(contentsOf: chars.dropFirst(2))
        return fixed == word ? nil : fixed
    }

    private static func isUppercaseLetter(_ ch: Character) -> Bool {
        ch.isLetter && ch.isUppercase && String(ch).lowercased() != String(ch)
    }

    private static func isLowercaseLetter(_ ch: Character) -> Bool {
        ch.isLetter && ch.isLowercase && String(ch).uppercased() != String(ch)
    }
}
