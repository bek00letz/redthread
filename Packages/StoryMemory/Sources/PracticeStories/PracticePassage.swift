import Foundation
import LanguageModels
import ProjectModel
import StoryMemory

/// A short invented passage with its names marked, to count what a model finds in it.
public struct PracticePassage: Sendable {
    /// One way a name is written in the passage.
    public struct Written: Hashable, Sendable {
        public var words: String
        public var isPerson: Bool
        /// Who or what it means here. Two people may be written the same way.
        public var who: Set<String>
    }

    public var name: String
    /// `seen` before any of this, or in the `first` or `second` set that a model had not read when it was scored.
    public var set: String
    public var isDark: Bool
    public var language: LanguageTag
    public var text: String
    public var names: [Written]
    /// The same as a book of its own.
    public var story: PracticeStory

    public var request: SuggestionRequest { SuggestionRequest(passage: text, language: language) }

    public static func all() throws -> [PracticePassage] { try passages(in: "passages") }

    public static func passages(in file: String) throws -> [PracticePassage] {
        let file = try String(contentsOf: PracticeStory.fixtures.appending(path: "\(file).txt"), encoding: .utf8)
        return try ("\n" + file).components(separatedBy: "\n# ").dropFirst().map { part in
            let head = part.prefix { $0 != "\n" }.components(separatedBy: " | ")
            let body = part.drop { $0 != "\n" }.trimmingCharacters(in: .newlines).replacingOccurrences(of: "\n\n", with: "\n")
            let (text, marks) = PracticeStory.unmarked(body, in: BlockID(UUID()))
            var names: [Written] = []
            for mark in marks where !mark.isThing {
                if let known = names.firstIndex(where: { simple($0.words) == simple(mark.words) }) { names[known].who.insert(mark.who) }
                else { names.append(Written(words: mark.words, isPerson: mark.isPerson, who: [mark.who])) }
            }
            let language = LanguageTag(stringLiteral: head[3]), paragraphs = part.drop { $0 != "\n" }.trimmingCharacters(in: .newlines)
            return PracticePassage(
                name: head[0], set: head[1], isDark: head[2] == "dark", language: language, text: text, names: names,
                story: try PracticeStory(name: head[0], chapters: [paragraphs], language: language)
            )
        }
    }

    /// "The captain" and "the captain" are written the same, and so are "St. Anne's" with one apostrophe or another.
    static func simple(_ words: String) -> String {
        words.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }
}

/// What a model found in some passages, against the marks.
public struct PassageScore: Sendable {
    public var passages = 0
    /// Passages it would not read, or whose answer could not be used.
    public var refused = 0, unanswered = 0
    /// Names written out as they are in the passage, with the right kind.
    public var whole = 0
    /// Names of which only a part was given, such as "Oda" for "Oda Brandt".
    public var cut: [String] = []
    /// Listed, but only a part of a name here, such as "Mr." or "Sergeant".
    public var parts: [String] = []
    public var wrongKind: [String] = []
    /// Whole names of which it is not said what they name.
    public var kindOpen: [String] = []
    public var missed: [String] = []
    /// Listed and in the passage, but not a name in it.
    public var notNames: [String] = []
    /// Listed and not in the passage at all.
    public var invented: [String] = []
    /// Of two forms that mean the same one, how many were said to, and which were said to and do not.
    public var same = 0, sameMissed: [String] = [], sameWrong: [String] = []

    public init() {}

    public mutating func add(_ passage: PracticePassage, _ answer: Suggestion?, _ problem: ModelProblem?) {
        passages += 1
        func simple(_ words: String) -> String { PracticePassage.simple(words) }
        guard let answer else {
            if problem == .refused { refused += 1 } else { unanswered += 1 }
            missed += passage.names.map(\.words)
            countPairs(passage, [])
            return
        }
        // Someone known only through family, such as "his wife", is no name, and the memory doesn't use them.
        var given: [Suggestion.Name] = []
        for name in answer.names where name.form != .implied && !given.contains(where: { simple($0.written) == simple(name.written) }) { given.append(name) }
        // The memory also uses a fuller name that was only given as the same person.
        for name in given {
            guard let fuller = name.sameAs, !given.contains(where: { simple($0.written) == simple(fuller) }) else { continue }
            given.append(.init(fuller, as: name.kind))
        }
        for name in passage.names {
            let own = simple(name.words)
            if let found = given.first(where: { simple($0.written) == own || simple($0.written) == "the " + own }) {
                switch found.kind {
                case .unknown: whole += 1; kindOpen.append(name.words)
                case .known(let kind): if (kind == .person) == name.isPerson { whole += 1 } else { wrongKind.append(name.words) }
                }
            } else if given.contains(where: { part in (" " + own + " ").contains(" " + simple(part.written) + " ") && !passage.names.contains { simple($0.words) == simple(part.written) } }) {
                cut.append(name.words)
            } else { missed.append(name.words) }
        }
        let text = " " + simple(passage.text) + " "
        for name in given where !passage.names.contains(where: { simple(name.written) == simple($0.words) || simple(name.written) == "the " + simple($0.words) }) {
            if !text.contains(" " + simple(name.written) + " ") { invented.append(name.written) }
            else if passage.names.contains(where: { (" " + simple($0.words) + " ").contains(" " + simple(name.written) + " ") }) { parts.append(name.written) }
            else { notNames.append(name.written) }
        }
        countPairs(passage, given)
    }

    private mutating func countPairs(_ passage: PracticePassage, _ given: [Suggestion.Name]) {
        func simple(_ words: String) -> String { PracticePassage.simple(words) }
        func who(_ words: String) -> Set<String>? { passage.names.first { simple($0.words) == simple(words) }?.who }
        var said: Set<Set<String>> = []
        for name in given {
            guard let other = name.sameAs, simple(other) != simple(name.written) else { continue }
            guard let one = who(name.written), let two = who(other) else { continue }
            if one.isDisjoint(with: two) { sameWrong.append("\(name.written) = \(other)") } else { said.insert(one.intersection(two)) }
        }
        let several = Dictionary(grouping: passage.names.flatMap { name in name.who.map { ($0, name.words) } }, by: \.0).filter { $0.value.count > 1 }
        for (one, forms) in several.sorted(by: { $0.key < $1.key }) {
            if said.contains(where: { $0.contains(one) }) { same += 1 } else { sameMissed.append(forms.map(\.1).joined(separator: " = ")) }
        }
    }

    public static let head = """
        | Way of asking | Refused | No answer | Whole names | Cut | Wrong kind | Missed | Part of a name | Not a name | Not in the text | Same person: found, missed, wrong |
        |---|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|
        """

    public func line(_ title: String) -> String {
        "| \(title) | \(refused) of \(passages) | \(unanswered) | \(whole) | \(cut.count) | \(wrongKind.count) | \(missed.count) | \(parts.count) | \(notNames.count) | \(invented.count) | \(same), \(sameMissed.count), \(sameWrong.count) |"
    }

    public var details: [String] {
        [("cut", cut), ("wrong kind", wrongKind), ("kind left open", kindOpen), ("missed", missed), ("only part of a name", parts), ("not a name", notNames), ("not in the text", invented), ("same person, missed", sameMissed), ("same person, wrong", sameWrong)]
            .filter { !$0.1.isEmpty }.map { "- \($0.0): \($0.1.joined(separator: ", "))" }
    }
}
