import Foundation

/// Ordinary facts about language, and nothing about any one story.
///
/// The word lists are English. In other languages the memory still finds names, but with weaker
/// reasons, and an answer about a name does not settle its mentions, because it cannot tell there which of them
/// look like something else.
public enum LanguageRules {
    /// "Ilse's", and "Ilse'll", "Ilse'd" and the like in speech.
    static let endings: Set<String> = ["s", "ll", "d", "ve", "re", "m"]

    /// A name as it can stand in a sentence, with either apostrophe: "Ilse", "Ilse's", "James'".
    static func forms(of name: String) -> Set<String> {
        var forms = Set(["'", "\u{2019}"].flatMap { mark in endings.map { name + mark + $0 } })
        if name.lowercased().hasSuffix("s") { forms.formUnion([name + "'", name + "\u{2019}"]) }
        return forms.union([name])
    }

    /// Words whose full stop does not end a sentence.
    static let abbreviations: Set<String> = [
        "mr", "mrs", "ms", "mx", "dr", "prof", "st", "rev", "capt", "lt", "sgt", "jr", "sr",
    ]

    public static let suffixes: Set<String> = ["jr", "sr", "junior", "senior", "ii", "iii", "iv"]
    static let possessives: Set<String> = ["my", "your", "his", "her", "its", "our", "their"]

    /// "The Marta" and "a Paul" are rarely the person called that.
    public static let articles: Set<String> = ["the", "a", "an"]

    /// Signs that a name belongs to more than one person, and to how many at least.
    static let markersBefore = ["another": 2, "other": 2, "different": 2, "second": 2, "third": 3, "fourth": 4]

    /// Words before a name that tell one from others with the same name, and which of them they mean.
    static let sides: [String: Side] = ["old": .elder, "older": .elder, "elder": .elder, "big": .elder, "young": .younger, "younger": .younger, "little": .younger]
    static let sideEndings: [String: Side] = [
        "senior": .numbered(1), "sr": .numbered(1), "elder": .elder, "junior": .numbered(2), "jr": .numbered(2), "younger": .younger,
        "ii": .numbered(2), "iii": .numbered(3), "iv": .numbered(4),
    ]
    /// "The younger Mara" has an elder one beside her. "Old Tom" may be the only Tom.
    static let comparatives: Set<String> = ["older", "elder", "younger"]
    /// "The less", "the sadder"
    static func isMeasure(_ word: String) -> Bool { ["more", "less", "worse"].contains(word) || word.count > 4 && word.hasSuffix("er") }
    static let demonstratives: Set<String> = ["this", "that"]
    static let countWords = ["two": 2, "both": 2, "several": 2, "three": 3, "four": 4, "five": 5, "six": 6]
    static let callingWords: Set<String> = ["called", "named", "christened"]
    static let alsoWords: Set<String> = ["also", "likewise"]
    static let relations: [String: Side.Relation] = [
        "father": .parent, "mother": .parent, "grandfather": .grandparent, "grandmother": .grandparent, "grandpa": .grandparent,
        "grandma": .grandparent, "granny": .grandparent, "uncle": .uncle, "aunt": .uncle, "auntie": .uncle,
        "son": .child, "daughter": .child, "child": .child, "baby": .child, "boy": .child, "girl": .child,
        "grandson": .grandchild, "granddaughter": .grandchild, "grandchild": .grandchild, "nephew": .nephew, "niece": .nephew,
    ]

    /// Words before a month or weekday that make it a date.
    static let beforeDates: Set<String> = [
        "in", "on", "of", "since", "until", "till", "by", "last", "next", "this", "every", "each",
        "early", "late", "mid", "during", "from", "to", "between",
    ]

    /// "Larkhouse stood in …": verbs that place one thing inside another.
    static let placingVerbs: Set<String> = ["is", "was", "lies", "lay", "stands", "stood", "sits", "sat"]
    static let insideWords: Set<String> = ["in", "inside", "within"]

    public static func isEnglish(_ language: String) -> Bool {
        language.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first == "en"
    }

    /// Days that are as good as a date in English and that the system has no list of. "Midsummer Common" is still a place.
    private static let otherDays: Set<String> = ["midsummer", "whitsuntide", "candlemas", "martinmas"]

    /// Months and weekdays in a language, from the system.
    public static func dateWords(_ language: String) -> Set<String> {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: language)
        let names = calendar.monthSymbols + calendar.standaloneMonthSymbols + calendar.weekdaySymbols
            + calendar.standaloneWeekdaySymbols
        return Set(names.map { $0.lowercased() }).union(isEnglish(language) ? otherDays : [])
    }

    // MARK: Alphabets

    /// The alphabet of a word's first letter, coarsely. Nil when it has none we compare.
    static func alphabet(_ word: String) -> Int? {
        for scalar in word.unicodeScalars where scalar.properties.isAlphabetic {
            switch scalar.value {
            case 0x41...0x24F, 0x1E00...0x1EFF: return 0
            case 0x370...0x3FF, 0x1F00...0x1FFF: return 1
            case 0x400...0x52F: return 2
            default: return Int(scalar.value >> 8) + 3
            }
        }
        return nil
    }

    /// The word in plain Latin letters.
    static func plainLatin(_ word: String) -> String {
        let latin = word.applyingTransform(.toLatin, reverse: false) ?? word
        let plain = latin.applyingTransform(.stripDiacritics, reverse: false) ?? latin
        return plain.lowercased().filter { $0.isLetter }
    }

    enum Likeness { case same, close }

    /// Compares two names word by word across alphabets. Nil when they share an alphabet or do not sound alike.
    static func likeness(_ first: [String], _ second: [String]) -> Likeness? {
        guard first.count == second.count, let one = first.first.flatMap(alphabet), let two = second.first.flatMap(alphabet),
              one != two else { return nil }
        var result = Likeness.same
        for (left, right) in zip(first, second) {
            let a = Array(plainLatin(left)), b = Array(plainLatin(right))
            if a == b { continue }
            guard min(a.count, b.count) >= 4, distance(a, b) <= max(1, min(a.count, b.count) / 4) else { return nil }
            result = .close
        }
        return result
    }

    /// Whether two words of different alphabets begin with the same three sounds, and one of them is as short as a nickname.
    ///
    /// Measured on 40 pairs such as "Kate" and "Катя" or "Vlad" and "Владимир": `likeness` knows 13 of them, this 30. Of all pairs
    /// of 83 first names of each alphabet, 22 more are asked about wrongly, which is one in every third book with ten people in each.
    static func beginAlike(_ one: String, _ two: String) -> Bool {
        guard let first = alphabet(one), let second = alphabet(two), first != second else { return false }
        let a = plainLatin(one), b = plainLatin(two)
        return min(a.count, b.count) >= 3 && min(a.count, b.count) <= 5 && a.prefix(3) == b.prefix(3)
    }

    /// How much alike two names sound, in any alphabet, from 0 to 1. Only for what to offer first, never to join anything.
    public static func soundsAlike(_ one: String, _ two: String) -> Double {
        func words(_ name: String) -> [[Character]] { name.split { !$0.isLetter }.map { Array(plainLatin(String($0))) }.filter { !$0.isEmpty } }
        return words(one).flatMap { a in words(two).map { b in 1 - Double(distance(a, b)) / Double(max(a.count, b.count)) } }.max() ?? 0
    }

    /// How many letters differ. Neither word may be empty.
    public static func distance(_ a: [Character], _ b: [Character]) -> Int {
        var row = Array(0...b.count)
        for i in 1...a.count {
            var diagonal = row[0]
            row[0] = i
            for j in 1...b.count {
                let above = row[j]
                row[j] = min(above + 1, row[j - 1] + 1, diagonal + (a[i - 1] == b[j - 1] ? 0 : 1))
                diagonal = above
            }
        }
        return row[b.count]
    }
}
