import Foundation
import PracticeStories
import ProjectModel
import StoryMemory
import Synchronization

/// Says the same about a name wherever it is written, like a model that never slips. Hand-written, not a model.
struct FakeModel: NameSuggester {
    var names: [Suggestion.Name]
    var inside: [Suggestion.Inside] = []
    var fingerprint = "fake"

    init(_ names: [Suggestion.Name], inside: [Suggestion.Inside] = []) {
        self.names = names
        self.inside = inside
    }

    init(people: [String], places: [String] = []) {
        self.init(people.map { .init($0, .person) } + places.map { .init($0, .place) })
    }

    func suggest(_ request: SuggestionRequest) async throws -> Suggestion {
        Suggestion(
            names: names.filter { request.passage.localizedCaseInsensitiveContains($0.written) },
            inside: inside.filter { request.passage.contains($0.quote) }
        )
    }
}

/// Counts what it is asked, and can answer in any way at all.
final class Asked: NameSuggester {
    let fingerprint = "asked", wordsAtOnce: Int
    private let passages = Mutex<[String]>([])
    private let answer: @Sendable (SuggestionRequest) async throws -> Suggestion

    init(atOnce wordsAtOnce: Int = 0, _ answer: @escaping @Sendable (SuggestionRequest) async throws -> Suggestion) {
        (self.wordsAtOnce, self.answer) = (wordsAtOnce, answer)
    }

    convenience init(_ model: FakeModel, atOnce wordsAtOnce: Int = 0) { self.init(atOnce: wordsAtOnce) { try await model.suggest($0) } }

    /// The passages asked about since last time.
    func take() -> [String] {
        passages.withLock { passages in
            defer { passages = [] }
            return passages
        }
    }

    func suggest(_ request: SuggestionRequest) async throws -> Suggestion {
        passages.withLock { $0.append(request.passage) }
        return try await answer(request)
    }
}

struct FakeOpinion: SecondOpinion {
    var opinions: [NameOpinion]
    func opinions(on texts: [WorldText]) async throws -> [NameOpinion] { opinions }
}

extension Project {
    /// Chapters of paragraphs with an empty line between them.
    static func story(_ chapters: String...) throws -> Project { try PracticeStory(name: "test", chapters: chapters).project }

    var world: WorldID { worlds[0].id }

    /// Types a new paragraph over an old one, which keeps its identity.
    mutating func rewrite(_ words: String, as new: String) throws {
        var ids = IdentityMaker()
        for id in outline.all {
            guard let range = sections[id]!.plainText.range(of: words) else { continue }
            let text = sections[id]!.plainText
            let low = range.lowerBound.utf16Offset(in: text)
            try replaceAll([TextReplacement(section: id, range: low..<(low + words.utf16.count), text: new)], ids: &ids)
            return
        }
        throw CocoaError(.fileNoSuchFile)
    }

    /// The nth place these words are written.
    func passage(_ words: String, _ number: Int = 0) -> Passage {
        var left = number
        for id in outline.all {
            for block in sections[id]!.blocks {
                var from = block.plainText.startIndex
                while let found = block.plainText.range(of: words, range: from..<block.plainText.endIndex) {
                    let low = found.lowerBound.utf16Offset(in: block.plainText)
                    if left == 0 { return Passage(block: block.id, range: low..<(low + words.utf16.count), quote: ExactString(words)) }
                    left -= 1
                    from = found.upperBound
                }
            }
        }
        fatalError("“\(words)” is not in the text")
    }
}

extension StoryRecord {
    /// The one entity with this name.
    func one(_ name: String) -> StoryEntity? {
        let found = entities.filter { $0.names.contains { $0.text == name } }
        return found.count == 1 ? found[0] : nil
    }

    /// Everything the record claims, as sure as it claims it.
    var certainties: [Certainty] {
        entities.flatMap { [$0.kindJudgement] + $0.names.map(\.judgement) + $0.mentions.map(\.judgement) }.map(\.certainty)
            + containments.map(\.judgement.certainty)
    }

    func certainty(of name: String, in entity: StoryEntity?) -> Certainty? {
        entity?.names.first { $0.text == name }?.judgement.certainty
    }

    func mention(at passage: Passage) -> (entity: StoryEntity, mention: Mention)? {
        for entity in entities {
            if let mention = entity.mentions.first(where: {
                $0.passage.block == passage.block && $0.passage.range.overlaps(passage.range)
            }) { return (entity, mention) }
        }
        return nil
    }

    /// Whether the author is asked if these two are one.
    func asksAbout(_ one: ItemID, _ two: ItemID) -> Bool {
        questions.contains { question in
            switch question.subject {
            case .same(let first, let second): Set([first, second]) == [one, two]
            case .which(let first, let options): (first == one && options.contains(two)) || (first == two && options.contains(one))
            case .kind, .shared, .meant, .inside: false
            }
        }
    }
}

extension FakeModel {
    func adding(_ name: Suggestion.Name) -> FakeModel {
        var copy = self
        copy.names.append(name)
        return copy
    }
}

enum PracticeStoryBuilder {
    static func story(chapters: Int, paragraphs: Int, _ text: (Int, Int) -> String) throws -> Project {
        try PracticeStory(name: "long", chapters: (0..<chapters).map { chapter in
            (0..<paragraphs).map { text(chapter, $0) }.joined(separator: "\n\n")
        }).project
    }
}
