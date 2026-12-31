import Foundation
import IdeaReader
import LanguageModels
import ProjectModel

/// Asks a language model about an idea. The author waits for this, so it goes before any reading in the background.
public struct IdeaAsker: IdeaModel {
    /// Raise this when the instructions or the shape of an answer change.
    private static let version = 7

    private let shared: SharedModel

    public init(_ shared: SharedModel) { self.shared = shared }

    public var name: String { shared.model.card.fingerprint(asking: "\(Self.version)") }

    public func check(_ text: String) throws {
        // A few words may be too little to tell a language by. Then it is simply tried.
        let language = MacWords.language(of: text).map { LanguageTag(name: ExactString($0.rawValue)) }
        if let problem = shared.model.problem(in: language) { throw problem }
    }

    public func answer(_ question: IdeaQuestion) async throws -> IdeaAnswer {
        switch question {
        case .people(let pieces): IdeaAnswer(things: Ask.things(try await ask(Ask.people, pieces)))
        case .morePeople(let pieces, let listed):
            IdeaAnswer(things: Ask.things(try await ask(Ask.morePeople, pieces, "Already on the list: \(listed.joined(separator: ", "))")))
        case .places(let pieces): IdeaAnswer(things: Ask.things(try await ask(Ask.places, pieces)))
        case .kinds(let pieces, let words):
            IdeaAnswer(kinds: Ask.kinds(try await ask(Ask.kinds, about: pieces.joined(separator: " ") + "\n\n" + numbered(words)), of: words))
        case .events(let pieces): IdeaAnswer(things: Ask.things(try await ask(Ask.events, pieces)))
        case .together(let events): IdeaAnswer(runs: Ask.runs(try await ask(Ask.together, events)))
        case .open(let pieces): IdeaAnswer(things: Ask.things(try await ask(Ask.open, pieces)))
        }
    }

    private func numbered(_ lines: [String]) -> String {
        lines.enumerated().map { "\($0.offset + 1). \($0.element.replacing("\n", with: " "))" }.joined(separator: "\n")
    }

    private func ask(_ instructions: String, _ lines: [String], _ last: String = "") async throws -> String {
        try await ask(instructions, about: numbered(lines) + (last.isEmpty ? "" : "\n\n" + last))
    }

    private func ask(_ instructions: String, about text: String) async throws -> String {
        try await shared.line.turn(.author) {
            try await shared.model.answer(ModelQuestion(instructions, about: text, mostTokens: 1000))
        }
    }
}
