import CryptoKit
import Foundation
import LanguageModels
import ProjectModel
import StoryFacts
import StoryMemory

/// Asks a language model what a chapter says about its people and places. The answer is plain lines, because every model can
/// write those.
public struct FactAsker: FactSuggester {
    private let model: any LanguageModel
    private let instructions: String
    /// Some sixty facts. More than that in one chapter is a model that repeats itself.
    private static let mostTokens = 2_000

    public init(_ model: any LanguageModel, kinds: [KindRow] = KindRow.standard) {
        self.model = model
        instructions = Self.instructions(kinds)
    }

    /// Follows the instructions.
    public var fingerprint: String {
        let asked = SHA256.hash(data: Data(instructions.utf8)).prefix(4).map { String(format: "%02x", $0) }.joined()
        return model.card.fingerprint(asking: "facts-\(asked)")
    }

    public var room: Int {
        model.card.room(beside: instructions + Self.question(FactQuestion(passage: "", people: [[""]], places: [[""]], language: "en")), answer: Self.mostTokens)
    }

    /// The kinds come from the same rows as everything else, so a new one is asked about without new instructions.
    private static func instructions(_ kinds: [KindRow]) -> String {
        func rows(_ about: EntityKind) -> String { kinds.asked.filter { $0.about == about }.map { "\($0.kind.name): \($0.means)" }.joined(separator: "\n") }
        return """
            You read fiction. You get a passage, and the people and places in it, one on each line, with other ways they are written after commas. \
            Write down what the passage says about each of them that is so for longer than a moment. One thing on each line, in this form and nothing else:
            name | kind | words | who
            Take the name from the lists, exactly as it is written there.
            The kind for a person is one of these. How old somebody looks is looks.
            \(rows(.person))
            The kind for a place is one of these:
            \(rows(.place))
            The words are copied from the passage, exactly and from one place. Take only as many as say it, such as "a short, broad man", and a "not" or "never" if there is one.
            If the sentence these words are in has no name of theirs, but "he", "she", "I" or "it", copy as "who" the words with the name that show who it is. \
            If nothing shows it, leave the line out. If the sentence names them, leave out "who".
            Only write what the passage says. Leave out what you only guess, what happens once, what somebody feels, thinks or does just now, where they are, \
            how people are related, and what somebody dreams, asks, supposes or denies. If the passage says nothing of this sort, write "none".

            For example, for the passage:
            Ysmay waited on the quay, a tall girl with ink on her cuffs. Captain Rudd was late again. He had lost two fingers to a winch, and he never said sorry. \
            The chandlery behind them smelled of tar. Ysmay was angry, and opened the door.
            People:
            Ysmay
            Captain Rudd
            Places:
            The chandlery
            you write:
            Ysmay | looks | a tall girl with ink on her cuffs
            Captain Rudd | body | had lost two fingers to a winch | Captain Rudd was late again
            Captain Rudd | habits | never said sorry | Captain Rudd was late again
            The chandlery | smell | smelled of tar
            """
    }

    static func question(_ question: FactQuestion) -> String {
        func list(_ title: String, _ names: [[String]]) -> String { names.isEmpty ? "" : "\n\n\(title):\n\(names.map { $0.joined(separator: ", ") }.joined(separator: "\n"))" }
        return "Passage:\n\(question.passage)" + list("People", question.people) + list("Places", question.places)
    }

    public func questions(for question: FactQuestion) -> [ModelQuestion] { [ask(question)] }

    private func ask(_ question: FactQuestion) -> ModelQuestion { ModelQuestion(instructions, about: Self.question(question), mostTokens: Self.mostTokens) }

    public func facts(in question: FactQuestion) async throws -> [SaidFact] {
        if let problem = model.problem(in: question.language) { throw problem }
        return try Self.facts(in: try await model.answer(ask(question)))
    }

    /// Strict on purpose: a line of another shape is ignored.
    static func facts(in answer: String) throws -> [SaidFact] {
        var facts: [SaidFact] = [], understood = 0
        for line in AnswerLines.read(answer) {
            let line = line.drop { !$0.isLetter }
            if line.lowercased().hasPrefix("none") { understood += 1; continue }
            let parts = line.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            guard (3...4).contains(parts.count), !parts.prefix(3).contains("") else { continue }
            understood += 1
            facts.append(SaidFact(parts[0], parts[1], quote: parts[2], shownBy: parts.count == 4 && !parts[3].isEmpty ? parts[3] : nil))
        }
        guard understood > 0 else { throw ModelProblem(notUnderstanding: answer) }
        return facts
    }
}
