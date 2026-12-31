import CryptoKit
import Foundation
import LanguageModels
import ProjectModel
import StoryFacts
import StoryMemory

/// Asks a language model what kind of thing a phrase is.
public struct PhraseAsker: PhraseSorter {
    private let model: any LanguageModel
    private let kinds: [KindRow]

    public init(_ model: any LanguageModel, kinds: [KindRow] = KindRow.standard) {
        self.model = model
        self.kinds = kinds
    }

    /// Follows the instructions.
    public var fingerprint: String {
        let asked = SHA256.hash(data: Data((instructions(.person) + instructions(.place)).utf8)).prefix(4).map { String(format: "%02x", $0) }.joined()
        return model.card.fingerprint(asking: asked)
    }

    /// The kinds come from the same rows as everything else, so a new one is asked about without new instructions.
    private func instructions(_ about: EntityKind) -> String {
        let rows = kinds.filter { $0.about == about }.map { "\($0.kind.name): \($0.means)" }.joined(separator: "\n")
        return switch about {
        case .person: """
            You sort a short phrase from a story that says something about one person. Answer with one word from this list and nothing else.
            \(rows)
            moment: something that happens once, a feeling, a thought, an idea, or where they are just now
            Answer moment when none of the others fits.

            Examples:
            was a clockmaker = work
            had grey hair = looks
            had a letter in her hand = moment
            always wore gloves = habits
            was angry = moment
            had a dog = belongings
            limped = body
            """
        case .place: """
            You sort a short phrase from a story that says something about one place: a town, a building, a room. Answer with one word from this list and nothing else.
            \(rows)
            moment: something that happens there once, or what somebody thinks of it
            Answer moment when none of the others fits.

            Examples:
            was a farm = is
            was built of red brick = look
            had three rooms = holds
            was dim = light
            was sold = moment
            was silent = sound
            """
        }
    }

    public func questions(for question: PhraseQuestion) -> [ModelQuestion] { [ask(question)] }

    private func ask(_ question: PhraseQuestion) -> ModelQuestion { ModelQuestion(instructions(question.about), about: question.phrase, mostTokens: 12) }

    public func sort(_ question: PhraseQuestion) async throws -> String {
        if let problem = model.problem(in: question.language) { throw problem }
        return try await model.answer(ask(question))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
