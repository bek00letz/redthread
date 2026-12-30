import Foundation
import ProjectModel
import StoryMemory
import StoryTime

/// An invented story with its marks, as a project. `Fixtures/README.md` describes the marks.
struct Story {
    struct Mark {
        var meaning: String
        var who: String?
        var place: String?
        var passage: Passage
    }

    var project: Project
    var marks: [Mark] = []
    var people: [(who: String, passage: Passage)] = []
    /// Passages that must be asked about together, and ones that must not be.
    var wrong: [[String]] = []
    var fine: [String] = []
    var places: [String] = []

    static func named(_ name: String) throws -> Story {
        let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/\(name).txt")
        let parts = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n===\n")
        var story = try Story(("\n" + parts[0]).components(separatedBy: "\n# ").dropFirst().map {
            $0.drop { $0 != "\n" }.trimmingCharacters(in: .newlines)
        })
        for line in parts[1].split(separator: "\n") {
            if line.hasPrefix("wrong: ") { story.wrong.append(line.dropFirst(7).components(separatedBy: " | ")) }
            if line.hasPrefix("places: ") { story.places = line.dropFirst(8).components(separatedBy: ", ") }
            if line.hasPrefix("fine: ") { story.fine.append(String(line.dropFirst(6))) }
        }
        return story
    }

    /// Chapters of paragraphs with an empty line between them.
    init(_ chapters: [String], form: FormID = .novel, language: LanguageTag = "en") throws {
        var ids = IdentityMaker(Dice(seed: 7))
        project = Project(id: ids.make(), language: language, form: form)
        for chapter in chapters {
            let id = try project.addSection(role: .chapter, ids: &ids)
            var blocks: [TextBlock] = []
            for paragraph in chapter.components(separatedBy: "\n\n") {
                let block: BlockID = ids.make(), isLetter = paragraph.hasPrefix("> ")
                let text = unmark(isLetter ? String(paragraph.dropFirst(2)) : paragraph, block)
                blocks.append(TextBlock(id: block, kind: isLetter ? .letter : .paragraph, text: ExactString(text)))
            }
            try project.setSection(ProjectSection(header: project.sections[id]!.header, opening: blocks))
        }
    }

    init(_ chapters: String...) throws { try self.init(chapters) }

    private mutating func unmark(_ text: String, _ block: BlockID) -> String {
        var plain = "", rest = text[...]
        while let open = rest.firstIndex(of: "{"), let close = rest[open...].firstIndex(of: "}") {
            plain += rest[..<open]
            let mark = rest[rest.index(after: open)..<close], bar = mark.firstIndex(of: "|")!
            let words = String(mark[mark.index(after: bar)...]), label = mark[..<bar].dropFirst(2), start = plain.utf16.count
            let passage = Passage(block: block, range: start..<start + words.utf16.count, quote: ExactString(words))
            if mark.hasPrefix("p:") {
                people.append((String(label), passage))
            } else {
                let parts = label.split(separator: "@")
                var meaning = String(parts[0]), who: String?
                if meaning.contains("age "), let last = meaning.split(separator: " ").last, last.first!.isLetter {
                    who = String(last)
                    meaning = String(meaning.dropLast(last.count + 1))
                }
                marks.append(Mark(meaning: meaning, who: who, place: parts.count > 1 ? String(parts[1]) : nil, passage: passage))
            }
            plain += words
            rest = rest[rest.index(after: close)...]
        }
        return plain + rest
    }

    /// Reads the people with a stand-in for a model that names everyone marked, or everyone in the list.
    func record(_ names: [String]? = nil) async -> StoryRecord {
        var full: [String: String] = [:]
        for (who, passage) in people where passage.quote.string.count > full[who, default: ""].count { full[who] = passage.quote.string }
        let suggested = names.map { $0.map { Suggestion.Name($0, .person) } }
            ?? people.map { .init($0.passage.quote.string, .person, sameAs: full[$0.who] == $0.passage.quote.string ? nil : full[$0.who]) }
        let all = Array(Set(suggested)) + places.map { Suggestion.Name($0, .place) }
        return await MemoryReader(suggester: Namer(names: all)).read(project).record
    }

    /// The nth place these words are written.
    func passage(_ words: String, _ number: Int = 0) -> Passage { project.passage(words, number) }
}

extension Project {
    func passage(_ words: String, _ number: Int = 0) -> Passage {
        var left = number
        for id in outline.all {
            for block in sections[id]!.blocks {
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
        fatalError("“\(words)” is not in the text")
    }
}

struct Namer: NameSuggester {
    let names: [Suggestion.Name]
    let fingerprint = "namer"
    func suggest(_ request: SuggestionRequest) async throws -> Suggestion {
        Suggestion(names: names.filter { request.passage.contains($0.written) })
    }
}

/// The same numbers every time for the same seed.
struct Dice: RandomNumberGenerator, Sendable {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
