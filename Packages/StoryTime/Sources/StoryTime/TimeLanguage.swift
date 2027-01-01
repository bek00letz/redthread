import StoryMemory

/// Everything the reading knows about one language. Another language is another value of this type, not more code.
public struct TimeLanguage: Sendable {
    /// A pattern of words and what it means when it is found.
    ///
    /// A pattern is written as its pieces with spaces between them:
    /// - `$month` is any word of that class, and its value is kept. Numbers have classes of their own: `$n` counts,
    ///   `$day` is a day of the month, `$year`, `$years` ("1890s"), `$ordinal`, `$hour` and `$minute`. `$who` is a
    ///   person or a pronoun, and `$whos` a pronoun with a short "is".
    /// - `on|by` is any of these words.
    /// - `,` `/` and `:` are those signs between two words. A sign at the start stands before the first word.
    /// - `?` after a piece makes it optional.
    /// - `START` is the beginning of a sentence, `STOP` a sign or the end of the paragraph, and `END` either a
    ///   `STOP` or a word of the class `boundary`. `UNCOUNTED` means that the next word is nothing that is counted.
    ///
    /// The longest pattern that fits wins, then the one listed first.
    public struct Rule: Sendable {
        public enum Kind: Sendable {
            case date, numericDate, bareYear, century, clock
            case later, earlier, ago, laterThan, earlierThan, next, same
            /// Comes after, without saying how many days: "an hour later". Only read where a scene opens.
            case soon
            case age, atAge, atAgeOrClock
        }

        var kind: Kind
        var pattern: String
        var found: Judgement.Found

        public init(_ kind: Kind, _ pattern: String, _ found: Judgement.Found = .likely) {
            self.kind = kind
            self.pattern = pattern
            self.found = found
        }
    }

    /// The first part of the language tag, such as "en".
    public var code: String
    /// Words and their values, by class. All in lower case.
    public var words: [String: [String: Int]]
    /// Classes that count only with a capital letter, where the language gives them one.
    public var capitalised: Set<String>
    public var rules: [Rule]

    public init(code: String, words: [String: [String: Int]], capitalised: Set<String> = [], rules: [Rule]) {
        self.code = code
        self.words = words
        self.capitalised = capitalised
        self.rules = rules
    }

    /// The value of a word of the class `unit`: "fortnight" is two weeks and "century" a hundred years.
    public static func unit(_ unit: Distance.Unit, times: Int = 1) -> Int { times * 10 + unit.rawValue }

    static func distance(_ value: Int) -> (unit: Distance.Unit, times: Int) {
        (Distance.Unit(rawValue: value % 10) ?? .day, value / 10)
    }
}

/// A language with its patterns taken apart, ready for reading.
struct ReadyLanguage: Sendable {
    enum Join: Sendable { case plain, comma, slash, colon }

    enum Test: Sendable {
        case `class`(String)
        case words(Set<String>)
        case join(Join)
        case start, stop, end, uncounted
    }

    struct Piece: Sendable {
        var test: Test
        var isOptional: Bool
    }

    struct Rule: Sendable {
        var kind: TimeLanguage.Rule.Kind
        var pieces: [Piece]
        var found: Judgement.Found
    }

    let language: TimeLanguage
    let rules: [Rule]
    /// Which rules can begin with a word, and which with a class, so most words are passed over at once.
    let byWord: [String: [Int]]
    let byClass: [String: [Int]]
    private let classes: [String: [String]]

    init(_ language: TimeLanguage) {
        self.language = language
        rules = language.rules.map { rule in
            Rule(kind: rule.kind, pieces: rule.pattern.split(separator: " ").map(Self.piece), found: rule.found)
        }
        var byWord: [String: [Int]] = [:], byClass: [String: [Int]] = [:]
        for (index, rule) in rules.enumerated() {
            for piece in rule.pieces {
                switch piece.test {
                case .class(let name): byClass[name, default: []].append(index)
                case .words(let words): for word in words { byWord[word, default: []].append(index) }
                case .join, .start, .stop, .end, .uncounted: continue
                }
                if !piece.isOptional { break }
            }
        }
        self.byWord = byWord
        self.byClass = byClass
        classes = byClass.keys.reduce(into: [:]) { result, name in
            for word in language.words[name, default: [:]].keys { result[word, default: []].append(name) }
        }
    }

    private static func piece(_ text: Substring) -> Piece {
        let isOptional = text.count > 1 && text.last == "?"
        let name = String(isOptional ? text.dropLast() : text)
        let test: Test = switch name {
        case ",": .join(.comma)
        case "/": .join(.slash)
        case ":": .join(.colon)
        case "START": .start
        case "STOP": .stop
        case "END": .end
        case "UNCOUNTED": .uncounted
        default: name.first == "$" ? .class(String(name.dropFirst())) : .words(Set(name.split(separator: "|").map(String.init)))
        }
        return Piece(test: test, isOptional: isOptional)
    }

    /// The classes a pattern can begin with that hold this word.
    func opening(_ word: String) -> [String] { classes[word] ?? [] }
    func value(_ name: String, _ word: String) -> Int? { language.words[name]?[word] }
    func has(_ name: String, _ word: String) -> Bool { language.words[name]?[word] != nil }

    /// "People", "metres", or any other word in the plural.
    func isCounted(_ word: String) -> Bool {
        ["counted", "measure", "currency", "unit"].contains { has($0, word) }
            || !has("notPlural", word) && (language.words["pluralEnding"] ?? [:]).keys.contains { word.count > $0.count + 2 && word.hasSuffix($0) }
    }
}
