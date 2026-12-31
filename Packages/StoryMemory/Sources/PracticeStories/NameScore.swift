import ProjectModel
import StoryMemory

/// The people and places of a reading against the marks: every way a name is written counts once in each text.
/// A title used in place of a name ("the doctor") is not counted, because only a model can know that it is one.
public struct NameScore: Sendable {
    public struct Row: Sendable {
        /// Found, and the right one of the two.
        public var right = 0
        /// Found, and the author is asked what it is.
        public var asked: [String] = []
        /// A person taken for a place, or the other way round.
        public var wrongKind: [String] = []
        public var missed: [String] = []
    }

    public var people = Row(), places = Row()
    /// Listed as a person or a place, and not a name, only part of one, or the name of a thing.
    public var wrong: [String] = []
    /// The same, but the author is asked what it is. Neither is one of the answers.
    public var wrongAsked: [String] = []

    public init() {}

    public mutating func add(_ story: PracticeStory, _ record: StoryRecord) {
        // The memory leaves a possessive ending out of a name, also where it belongs to it, as in "St. Anne's".
        func simple(_ words: String) -> String {
            let words = PracticePassage.simple(words)
            return words.hasSuffix(" s") ? String(words.dropLast(2)) : words
        }
        // Nil for one that the author is asked about.
        var found: [String: EntityKind?] = [:]
        func kind(_ entity: StoryEntity) -> EntityKind? { if case .known(let kind) = entity.kind { kind } else { nil } }
        for entity in record.entities where entity.isNamed || entity.kindJudgement.certainty == .question {
            for name in entity.names where !name.text.isEmpty {
                found[simple(name.text)] = .some(entity.kindJudgement.certainty == .question ? nil : kind(entity))
            }
        }
        for entity in record.entities where !entity.isNamed { for name in entity.names where !name.text.first!.isLowercase { found[simple(name.text)] = .some(kind(entity)) } }
        let marks = story.marks.filter { !$0.isTitle && !$0.isThing }
        for (words, marks) in Dictionary(grouping: marks, by: { simple($0.words) }).sorted(by: { $0.key < $1.key }) {
            var row = Row()
            let name = marks[0].words, isPerson = marks[0].isPerson
            if let kind = found[words] {
                if kind == nil { row.asked = [name] } else if (kind == .person) == marks[0].isPerson || Set(marks.map(\.isPerson)).count > 1 { row.right = 1 } else { row.wrongKind = [name] }
            } else { row.missed = [name] }
            if isPerson { people += row } else { places += row }
        }
        let known = Set(marks.map { simple($0.words) })
        for (words, kind) in found.sorted(by: { $0.key < $1.key }) where !known.contains(words) {
            if let kind { wrong.append("\(words) (\(kind.rawValue))") } else { wrongAsked.append(words) }
        }
    }

    public static let head = """
        | Text and who read it | People: right | asked | wrong kind | missed | Places: right | asked | wrong kind | missed | No name: listed | asked |
        |---|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|
        """

    public func line(_ title: String) -> String {
        let counts = [people, places].flatMap { [$0.right, $0.asked.count, $0.wrongKind.count, $0.missed.count] } + [wrong.count, wrongAsked.count]
        return "| \(title) | \(counts.map(String.init).joined(separator: " | ")) |"
    }

    public var details: [String] {
        [("people, asked", people.asked), ("people taken for places", people.wrongKind), ("people missed", people.missed),
         ("places, asked", places.asked), ("places taken for people", places.wrongKind), ("places missed", places.missed),
         ("no name, listed", wrong), ("no name, asked", wrongAsked)]
            .filter { !$0.1.isEmpty }.map { "- \($0.0): \($0.1.joined(separator: ", "))" }
    }
}

extension NameScore.Row {
    static func += (left: inout Self, right: Self) {
        left.right += right.right
        left.asked += right.asked
        left.wrongKind += right.wrongKind
        left.missed += right.missed
    }
}
