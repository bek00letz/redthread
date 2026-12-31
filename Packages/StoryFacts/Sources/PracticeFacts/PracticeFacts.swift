import Foundation
import LanguageModels
import ProjectModel
import StoryFacts
import StoryMemory
import StoryTime

/// An invented text with its marks, as a project. `Fixtures/README.md` describes the marks. The recorder and the tests
/// build it the same way, so a recorded answer belongs to exactly the phrase the tests ask about.
public struct PracticeText: Sendable {
    public struct Mark: Hashable, Sendable {
        public var who: String
        public var kind: String
        public var words: String
        /// `told`, `said`, `said by runa` or `open`.
        public var how: String
        /// Right if found, not counted as missed.
        public var isOptional: Bool
    }

    public var name: String
    public var project: Project
    /// The names of each person and place, the fullest first.
    public var names: [(who: String, kind: EntityKind, names: [String])] = []
    public var marks: [Mark] = []
    public var pairs: [[String]] = []
    public var fine: [[String]] = []
    public var nothing: [String: [String]] = [:]

    public static var fixtures: URL {
        URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Tests/StoryFactsTests/Fixtures").standardizedFileURL
    }

    public static func recording(_ name: String) -> URL { fixtures.appending(path: "recorded-\(name).json") }

    public static func story(_ name: String) throws -> PracticeText {
        let parts = try String(contentsOf: fixtures.appending(path: "\(name).txt"), encoding: .utf8).components(separatedBy: "\n===\n")
        var text = PracticeText(name: name, chapters: ("\n" + parts[0]).components(separatedBy: "\n# ").dropFirst().map {
            $0.drop { $0 != "\n" }.trimmingCharacters(in: .newlines)
        })
        for line in parts[1].split(separator: "\n").map(String.init) {
            let colon = line.range(of: ": ")!, rest = String(line[colon.upperBound...]), fields = rest.components(separatedBy: " | ")
            switch line[..<colon.lowerBound] {
            case "person", "place":
                let sides = rest.components(separatedBy: " = ")
                text.names.append((sides[0], line.hasPrefix("person") ? .person : .place, sides[1].components(separatedBy: " / ")))
            case "fact", "maybe": text.marks.append(Mark(who: fields[0], kind: fields[1], words: fields[2], how: fields[3], isOptional: line.hasPrefix("maybe")))
            case "pair": text.pairs.append(fields)
            case "fine": text.fine.append(fields)
            case "nothing":
                let sides = rest.components(separatedBy: " = ")
                text.nothing[sides[0]] = sides[1].components(separatedBy: ", ")
            default: preconditionFailure("“\(line)” is no mark")
            }
        }
        return text
    }

    /// The trick sentences, each a project of its own, with what is expected of it.
    public static func sentences() throws -> [(text: PracticeText, none: [Mark])] {
        let file = try String(contentsOf: fixtures.appending(path: "single-sentences.txt"), encoding: .utf8)
        let parts = file.components(separatedBy: "\n\n").map { $0.split(separator: "\n").map(String.init) }
        func list(_ line: String) -> [String] { line.components(separatedBy: ": ")[1].components(separatedBy: ", ") }
        let people = list(parts[0][0]), places = list(parts[0][1])
        return parts.dropFirst().map { lines in
            let lines = lines.filter { !$0.hasPrefix("#") }
            var text = PracticeText(name: "single-sentences", chapters: [String(lines[0].dropFirst(2))])
            for name in people where name.contains(" ") {
                let short = name.components(separatedBy: " ")[0]
                text.names.append((short, .person, [name, short]))
            }
            text.names += places.map { ($0, .place, [$0]) }
            var none: [Mark] = []
            for line in lines.dropFirst() {
                let fields = line.drop { $0 != " " }.dropFirst().components(separatedBy: " | ")
                switch line.prefix(4) {
                case "fact": text.marks.append(Mark(who: fields[0], kind: fields[1], words: fields[2], how: fields[3], isOptional: false))
                case "none": none.append(Mark(who: fields[0], kind: "", words: fields[1], how: "", isOptional: false))
                case "pair": text.pairs.append(fields)
                default: text.fine.append(fields)
                }
            }
            return (text, none)
        }
    }

    /// Chapters of paragraphs with an empty line between them.
    public init(name: String = "test", chapters: [String], language: LanguageTag = "en") {
        self.name = name
        var ids = IdentityMaker(Dice(seed: 7))
        project = Project(id: ids.make(), language: language)
        for chapter in chapters {
            let id = try! project.addSection(role: .chapter, ids: &ids)
            let blocks = chapter.components(separatedBy: "\n\n").map { paragraph in
                let isLetter = paragraph.hasPrefix("> ")
                return TextBlock(id: ids.make(), kind: isLetter ? .letter : .paragraph, text: ExactString(isLetter ? String(paragraph.dropFirst(2)) : paragraph))
            }
            try! project.setSection(ProjectSection(header: project.sections[id]!.header, opening: blocks))
        }
    }

    /// Finds the people and places with a stand-in for a model that names everyone listed, and an author who has said
    /// which names belong together.
    public func record() async -> StoryRecord {
        let all = names.flatMap { one in one.names.map { Suggestion.Name($0, one.kind, sameAs: $0 == one.names[0] ? nil : one.names[0]) } }
        let world = project.worlds[0].id
        let answers = names.flatMap { one in
            one.names.dropFirst().map { AuthorAnswer.same(one.names[0], $0, in: world) } + one.names.map { .kind($0, one.kind, in: world) }
        }
        return await MemoryReader(suggester: Namer(names: all)).read(project, answers: answers).record
    }

    /// The first place these words are written.
    public func passage(_ words: String, _ number: Int = 0) -> Passage? {
        var left = number
        for id in project.outline.all {
            for block in project.sections[id]!.blocks {
                let text = block.plainText
                var from = text.startIndex
                while let found = text.range(of: words, range: from..<text.endIndex) {
                    let low = found.lowerBound.utf16Offset(in: text)
                    if left == 0 { return Passage(block: block.id, range: low..<(low + words.utf16.count), quote: ExactString(words)) }
                    left -= 1
                    from = found.upperBound
                }
            }
        }
        return nil
    }
}

struct Namer: NameSuggester {
    let names: [Suggestion.Name]
    let fingerprint = "namer"
    func suggest(_ request: SuggestionRequest) async throws -> Suggestion { Suggestion(names: names.filter { request.passage.localizedCaseInsensitiveContains($0.written) }) }
}

/// The same numbers every time for the same seed.
public struct Dice: RandomNumberGenerator, Sendable {
    private var state: UInt64
    public init(seed: UInt64) { state = seed }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Raw answers of a real model, each with the phrase it was given for. Nil where it gave none.
public struct Recording: Codable, Sendable {
    public var model: String
    /// By person or place, then by phrase.
    public var answers: [String: [String: String]]

    public init(model: String, answers: [String: [String: String]]) {
        self.model = model
        self.answers = answers
    }

    public static func load(_ name: String) throws -> Recording {
        try JSONDecoder().decode(Recording.self, from: Data(contentsOf: PracticeText.recording(name)))
    }
}

/// Answers from a recording. A phrase that isn't in it fails loudly in the report.
public struct Recorded: PhraseSorter {
    public let recording: Recording
    public var fingerprint: String { recording.model }
    public init(_ recording: Recording) { self.recording = recording }
    public func sort(_ question: PhraseQuestion) async throws -> String {
        guard let answer = recording.answers[question.about.rawValue]?[question.phrase] else { throw ModelProblem.refused }
        return answer
    }
}
