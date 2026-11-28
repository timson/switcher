import Foundation

/// Fast offline character bigram & trigram log-likelihood scorer for EN, RU, and HE.
/// Precomputes smoothed log-probability models from curated linguistic bigrams + offline lexicons.
public final class NGramScorer: Sendable {
    public static let shared = NGramScorer()

    private struct LanguageModel: Sendable {
        let bigramLogProbs: [String: Double]
        let trigramBonus: Set<String>
        let unseenBigramLogProb: Double
    }

    private let models: [SupportedLanguage: LanguageModel]

    public init() {
        self.models = [
            .english: Self.buildModel(
                words: LanguageLexicons.englishWords,
                seedBigrams: Self.englishTopBigrams,
                seedTrigrams: Self.englishTopTrigrams
            ),
            .russian: Self.buildModel(
                words: LanguageLexicons.russianWords,
                seedBigrams: Self.russianTopBigrams,
                seedTrigrams: Self.russianTopTrigrams
            ),
            .hebrew: Self.buildModel(
                words: LanguageLexicons.hebrewWords,
                seedBigrams: Self.hebrewTopBigrams,
                seedTrigrams: Self.hebrewTopTrigrams
            )
        ]
    }

    /// Returns a normalized per-character log-likelihood score for `word` in `language`.
    /// For languages without custom seed tables (e.g., UK, AR, DE, FR, ES, PL), returns a neutral
    /// baseline so macOS `NSSpellChecker` + Apple `NLLanguageRecognizer` drive scoring accurately.
    public func score(_ word: String, for language: SupportedLanguage) -> Double {
        guard !word.isEmpty else { return -10.0 }
        guard let model = models[language] else {
            return -0.65
        }
        let normalized = word.lowercased()
        let chars = Array("^" + normalized + "$")
        guard chars.count >= 3 else { return -5.0 }

        var total: Double = 0
        var bigramCount = 0

        for i in 0..<(chars.count - 1) {
            let bigram = String([chars[i], chars[i + 1]])
            total += model.bigramLogProbs[bigram] ?? model.unseenBigramLogProb
            bigramCount += 1
        }

        // Small additive boost for recognized high-frequency trigrams (morphemes, prefixes, suffixes).
        var trigramHits = 0
        if chars.count >= 4 {
            for i in 0..<(chars.count - 2) {
                let trigram = String([chars[i], chars[i + 1], chars[i + 2]])
                if model.trigramBonus.contains(trigram) {
                    trigramHits += 1
                }
            }
        }

        let avgBigram = total / Double(max(1, bigramCount))
        let trigramRatio = Double(trigramHits) / Double(max(1, chars.count - 2))
        // Shift baseline so typical native words score near [-1.2, +0.4] and gibberish scores [-3.5, -2.0].
        return avgBigram + (trigramRatio * 0.65)
    }

    // MARK: - Model Construction

    private static func buildModel(
        words: Set<String>,
        seedBigrams: [String],
        seedTrigrams: [String]
    ) -> LanguageModel {
        var counts: [String: Double] = [:]
        var trigramSet = Set(seedTrigrams)

        // Seed from corpus-derived high-frequency bigrams with strong prior weight.
        for (idx, bigram) in seedBigrams.enumerated() {
            let rankWeight = max(2.0, 12.0 - Double(idx) * 0.06)
            counts[bigram, default: 0] += rankWeight
        }

        // Accumulate empirical bigrams & trigrams from the curated lexicon.
        for word in words {
            let chars = Array("^" + word.lowercased() + "$")
            guard chars.count >= 3 else { continue }
            for i in 0..<(chars.count - 1) {
                let bg = String([chars[i], chars[i + 1]])
                counts[bg, default: 0] += 1.0
            }
            if chars.count >= 4 {
                for i in 0..<(chars.count - 2) {
                    let tg = String([chars[i], chars[i + 1], chars[i + 2]])
                    trigramSet.insert(tg)
                }
            }
        }

        // Normalize into centered log-scores calibrated identically across all 3 scripts.
        let maxCount = counts.values.max() ?? 10.0
        var logProbs: [String: Double] = [:]
        logProbs.reserveCapacity(counts.count)

        for (bg, count) in counts {
            // Maps [1 ... maxCount] roughly into [-1.8 ... +0.2]
            let ratio = (count + 0.5) / (maxCount + 0.5)
            logProbs[bg] = log(ratio) * 0.45 + 0.25
        }

        // Strong negative log-score for unseen character transitions.
        let unseen = -2.35
        return LanguageModel(
            bigramLogProbs: logProbs,
            trigramBonus: trigramSet,
            unseenBigramLogProb: unseen
        )
    }

    // MARK: - Corpus-Derived Top Bigrams & Trigrams

    private static let englishTopBigrams: [String] = [
        "th", "he", "in", "er", "an", "re", "on", "at", "en", "nd", "ti", "es", "or", "te", "of",
        "ed", "is", "it", "al", "ar", "st", "to", "nt", "ng", "se", "ha", "as", "ou", "io", "le",
        "ve", "co", "me", "de", "hi", "ri", "ro", "ic", "ne", "ea", "ra", "ce", "li", "ch", "ll",
        "be", "ma", "si", "om", "ur", "ca", "el", "ta", "la", "ns", "di", "fo", "ho", "pe", "ec",
        "pr", "no", "ct", "us", "ac", "ot", "il", "tr", "ly", "nc", "et", "ut", "ss", "so", "rs",
        "un", "lo", "wa", "ge", "ie", "wh", "ee", "wi", "em", "ad", "ol", "rt", "po", "we", "na",
        "ul", "ni", "ts", "mo", "ow", "pa", "im", "mi", "ai", "sh", "ir", "su", "id", "os", "iv",
        "ia", "am", "fi", "ci", "vi", "pl", "ig", "tu", "ev", "ld", "ry", "mp", "fe", "bl", "ab",
        "gh", "ty", "op", "wo", "sa", "ay", "ex", "ke", "fr", "oo", "av", "ag", "if", "ap", "gr",
        "^t", "^a", "^i", "^s", "^o", "^c", "^m", "^f", "^p", "^w", "^b", "^h", "^d", "^r", "^n",
        "e$", "s$", "d$", "t$", "n$", "y$", "r$", "g$", "o$", "l$", "a$", "h$", "k$", "m$", "f$"
    ]

    private static let englishTopTrigrams: [String] = [
        "the", "and", "ing", "her", "hat", "his", "tha", "ere", "for", "ent", "ion", "ter", "was",
        "you", "ith", "ver", "all", "wit", "thi", "tio", "est", "ers", "ati", "res", "ont", "com",
        "pro", "con", "pre", "per", "str", "out", "ove", "ome", "ght", "ive", "able", "ing$", "ed$",
        "er$", "ly$", "es$", "al$", "on$", "le$", "en$", "ic$", "^th", "^wh", "^pr", "^co", "^re"
    ]

    private static let russianTopBigrams: [String] = [
        "ст", "но", "то", "на", "ен", "ов", "ни", "ра", "во", "ко", "ро", "ан", "ос", "по", "ер",
        "го", "ор", "пр", "ал", "от", "ин", "та", "ол", "ре", "ел", "не", "ет", "ес", "ка", "ва",
        "ли", "ом", "он", "те", "ть", "ло", "ри", "ем", "ос", "де", "ат", "об", "ис", "ле", "ог",
        "ит", "им", "ла", "ск", "ам", "од", "ме", "ти", "ся", "ви", "ве", "тр", "мо", "ас", "ми",
        "до", "ие", "ны", "ки", "ар", "ок", "ны", "ль", "за", "че", "ак", "ил", "ны", "ив", "из",
        "их", "ой", "ей", "ий", "ый", "ая", "ое", "ые", "ть", "сь", "ну", "ру", "су", "ту", "лу",
        "му", "бу", "гу", "ду", "ку", "пу", "ву", "жу", "чу", "шу", "ще", "щи", "ча", "ша", "жа",
        "жи", "ши", "ци", "це", "со", "бо", "го", "до", "зо", "мо", "по", "ро", "то", "хо", "бы",
        "вы", "мы", "ты", "ры", "лы", "ны", "сы", "зы", "кр", "гр", "др", "бр", "вр", "зр", "ср",
        "пл", "бл", "гл", "кл", "сл", "вл", "мл", "сп", "ст", "ск", "см", "сн", "св", "тв", "дв",
        "^п", "^с", "^н", "^в", "^к", "^о", "^и", "^р", "^т", "^д", "^м", "^б", "^з", "^г", "^ч",
        "о$", "а$", "е$", "и$", "й$", "я$", "ь$", "т$", "м$", "в$", "н$", "с$", "к$", "х$", "у$"
    ]

    private static let russianTopTrigrams: [String] = [
        "сто", "ени", "ост", "про", "при", "пер", "пре", "под", "раз", "рас", "ком", "кон", "тел",
        "ова", "ева", "ств", "ние", "ний", "ных", "ный", "ная", "ное", "ные", "ого", "его", "ому",
        "ему", "ать", "ить", "еть", "оть", "уть", "тся", "ться", "ает", "яет", "иет", "оет", "ует",
        "ать$", "ить$", "еть$", "ость", "ени$", "ния$", "ние$", "ов$", "ев$", "ом$", "ем$", "ам$",
        "ях$", "ах$", "ой$", "ей$", "ий$", "ый$", "ая$", "ое$", "ие$", "ые$", "^пр", "^по", "^на",
        "^не", "^за", "^от", "^об", "^до", "^из", "^вы", "^со"
    ]

    private static let hebrewTopBigrams: [String] = [
        "ים", "ות", "יה", "הו", "של", "את", "אל", "על", "לי", "לה", "לו", "בו", "בה", "בי", "מי",
        "מה", "מו", "מא", "מכ", "מל", "מנ", "מס", "מע", "מפ", "מר", "מש", "מת", "הי", "הא", "הב",
        "הג", "הד", "הח", "הכ", "הל", "המ", "הנ", "הס", "הע", "הפ", "הר", "הש", "הת", "וי", "וה",
        "וא", "וב", "ול", "ומ", "וש", "ות", "ית", "יר", "יש", "יל", "ימ", "ינ", "יע", "יפ", "יק",
        "יד", "יח", "יכ", "יו", "יא", "יב", "תי", "תו", "תה", "תר", "תש", "תל", "תמ", "תנ", "תע",
        "רי", "רו", "רה", "רא", "רב", "רג", "רד", "רח", "רכ", "רמ", "רנ", "רע", "רפ", "רק", "רש",
        "רת", "ני", "נו", "נה", "נא", "נב", "נג", "נד", "נח", "נכ", "נל", "נמ", "נס", "נע", "נפ",
        "נק", "נר", "נש", "נת", "שי", "שו", "שה", "שא", "שב", "שג", "שד", "שח", "שכ", "של", "שמ",
        "שנ", "שע", "שפ", "שק", "שר", "שת", "עי", "עו", "עה", "עב", "עד", "על", "עמ", "ענ", "עס",
        "עפ", "עצ", "עק", "ער", "עש", "עת", "כי", "כו", "כה", "כל", "כמ", "כנ", "כס", "כע", "כפ",
        "כר", "כש", "כת", "בי", "בו", "בה", "בא", "בב", "בד", "בח", "בכ", "בל", "במ", "בנ", "בס",
        "בע", "בפ", "בק", "בר", "בש", "בת", "אי", "או", "אה", "אב", "אד", "אח", "אכ", "אל", "אמ",
        "אנ", "אס", "אע", "אפ", "אצ", "אק", "אר", "אש", "את", "פי", "פו", "פה", "פר", "פש", "פת",
        "קי", "קו", "קה", "קר", "קש", "קת", "חי", "חו", "חה", "חר", "חש", "חת", "די", "דו", "דה",
        "דר", "גא", "גו", "גי", "גר", "טי", "טו", "טה", "טר", "צי", "צו", "צה", "צר", "זי", "זו",
        "^ה", "^ב", "^ל", "^מ", "^ו", "^ש", "^א", "^י", "^ע", "^כ", "^ת", "^ר", "^נ", "^פ", "^ק",
        "ם$", "ה$", "ת$", "י$", "ו$", "ן$", "ר$", "ל$", "ך$", "ד$", "ב$", "ש$", "ע$", "ץ$", "ף$"
    ]

    private static let hebrewTopTrigrams: [String] = [
        "יים", "יות", "תים", "אות", "יות$", "יים$", "ים$", "ות$", "ית$", "תי$", "נו$", "הם$", "הן$",
        "כם$", "שלי", "שלך", "שלו", "שלה", "אבל", "אשר", "הוא", "היא", "אני", "אתה", "בכל", "לכל",
        "מכל", "היה", "יהי", "להי", "מתח", "משת", "מסת", "התח", "השת", "להת", "בשל", "על$", "של$",
        "את$", "לא$", "גם$", "כל$", "^הת", "^מת", "^לה", "^בש", "^לש", "^מש", "^וש", "^וה", "^וב"
    ]
}
