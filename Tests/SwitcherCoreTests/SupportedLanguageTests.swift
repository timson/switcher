import Testing
@testable import SwitcherCore

@Suite("SupportedLanguage")
struct SupportedLanguageTests {
    @Test("Matches input sources by language code and source ID")
    func matchesInputSourcesByLanguageCodeAndSourceID() {
        #expect(SupportedLanguage.match(sourceID: "com.apple.keylayout.US", languageCodes: ["en"]) == .english)
        #expect(SupportedLanguage.match(sourceID: "com.apple.keylayout.ABC", languageCodes: []) == .english)
        #expect(SupportedLanguage.match(sourceID: "com.apple.keylayout.Russian-Phonetic", languageCodes: ["ru"]) == .russian)
        #expect(SupportedLanguage.match(sourceID: "com.apple.keylayout.RussianWin", languageCodes: ["ru-RU"]) == .russian)
        #expect(SupportedLanguage.match(sourceID: "com.apple.keylayout.Hebrew", languageCodes: ["he"]) == .hebrew)
        #expect(SupportedLanguage.match(sourceID: "com.apple.keylayout.Hebrew-QWERTY", languageCodes: ["iw"]) == .hebrew)
        #expect(SupportedLanguage.match(sourceID: "com.apple.keylayout.Ukrainian-PC", languageCodes: ["uk"]) == .ukrainian)
        #expect(SupportedLanguage.match(sourceID: "com.apple.keylayout.Arabic", languageCodes: ["ar"]) == .arabic)
        #expect(SupportedLanguage.match(sourceID: "com.apple.keylayout.French", languageCodes: ["fr"]) == .french)
        #expect(SupportedLanguage.match(sourceID: "com.apple.keylayout.German", languageCodes: ["de"]) == .german)
        #expect(SupportedLanguage.match(sourceID: "com.apple.keylayout.Japanese", languageCodes: ["ja"]) == nil)
    }

    @Test("Next language cycling wraps around")
    func nextLanguageCyclingWrapsAround() {
        let all: [SupportedLanguage] = [.english, .russian, .hebrew]
        #expect(SupportedLanguage.nextLanguage(after: .english, in: all) == .russian)
        #expect(SupportedLanguage.nextLanguage(after: .russian, in: all) == .hebrew)
        #expect(SupportedLanguage.nextLanguage(after: .hebrew, in: all) == .english)
        #expect(SupportedLanguage.nextLanguage(after: nil, in: all) == .english)

        let two: [SupportedLanguage] = [.english, .hebrew]
        #expect(SupportedLanguage.nextLanguage(after: .english, in: two) == .hebrew)
        #expect(SupportedLanguage.nextLanguage(after: .hebrew, in: two) == .english)
    }
}
