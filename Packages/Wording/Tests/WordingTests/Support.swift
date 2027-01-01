import Foundation
import InventedText
import LanguageModels
import ProjectModel
import Synchronization
import Testing
@testable import Wording

/// Somebody who answers as they are told and remembers what they were asked.
final class Invented: LanguageModel {
    let card = ModelCard(name: "Invented", version: "1")
    private let answers: Mutex<[String]>, heard = Mutex<[ModelQuestion]>([])
    private let trouble: ModelProblem?

    init(_ answers: String..., trouble: ModelProblem? = nil) {
        self.answers = Mutex(answers)
        self.trouble = trouble
    }

    var asked: [ModelQuestion] { heard.withLock { $0 } }
    func problem(in language: LanguageTag?) -> ModelProblem? { trouble }
    func answer(_ question: ModelQuestion) async throws -> String {
        heard.withLock { $0.append(question) }
        return answers.withLock { $0.isEmpty ? "" : $0.removeFirst() }
    }
}

/// An invented book with one chapter.
struct Book {
    var project: Project
    let id: SectionID
    static let names: Set<String> = ["Ysmay", "Ysmay Farrow", "Brannoch", "Corrin Tarn", "Tollen Quay"]

    init(_ paragraphs: String..., language: LanguageTag = "en", kind: BlockKind = .paragraph) throws {
        var ids = IdentityMaker(InventedText.Dice(7))
        project = Project(id: ids.make(), title: "", language: language)
        id = try project.addSection(role: .chapter, ids: &ids)
        let header = try #require(project.sections[id]?.header)
        try project.setSection(ProjectSection(header: header, opening: paragraphs.map { TextBlock(id: ids.make(), kind: kind, text: ExactString($0)) }))
    }

    /// Without the line break after the last paragraph.
    var text: String { String((project.sections[id]?.plainText ?? "").dropLast()) }

    /// Where these words are in the chapter.
    func place(_ words: String) throws -> Range<Int> { try #require(Range((text as NSString).range(of: words))) }

    func select(_ words: String) throws -> SelectedWords { try SelectedWords(try place(words), in: id, of: project, names: Self.names) }

    /// Why there is no help with these words.
    func refusal(_ words: String) throws -> SelectedWords.Unsuited? {
        do { _ = try select(words) } catch let reason as SelectedWords.Unsuited { return reason }
        return nil
    }

    mutating func look(_ words: String, _ style: InlineStyle) throws { try project.mark(try place(words), in: id) { $0.styles.insert(style) } }

    /// The words that have a look, each with its place.
    func looking(_ style: InlineStyle) -> [String] {
        (project.sections[id]?.blocks ?? []).flatMap(\.inlines).compactMap { if case .text(let text, let marks) = $0, marks.styles.contains(style) { text.string } else { nil } }
    }
}
