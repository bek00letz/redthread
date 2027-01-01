import CryptoKit
import Foundation
import LanguageModels
import ProjectModel
import StoryFacts

/// Asks a language model how the people of a chapter are tied to each other. The answer is plain lines, because every model can
/// write those.
public struct TieAsker: TieSuggester {
    private let model: any LanguageModel
    /// Some forty ties. More than that in one chapter is a model that repeats itself.
    private static let mostTokens = 1_000

    public init(_ model: any LanguageModel) { self.model = model }

    /// Follows the instructions.
    public var fingerprint: String {
        let asked = SHA256.hash(data: Data(Self.instructions.utf8)).prefix(4).map { String(format: "%02x", $0) }.joined()
        return model.card.fingerprint(asking: "ties-\(asked)")
    }

    public var room: Int { model.card.room(beside: Self.instructions + Self.question(TieQuestion(passage: "", people: [], language: "en")), answer: Self.mostTokens) }

    static let instructions = """
        You read fiction. You get a passage and the people in it, one on each line, with other ways they are written after commas. \
        Say how they are tied to each other: family, marriage, friends, enemies, and who works for whom. One tie on each line, in this form and nothing else:
        name | tie | name | words
        The first person is the tie of the second. "Orla Rudd | mother | Ysmay Thole" means that Orla Rudd is the mother of Ysmay Thole.
        Take the names from the list, exactly as they are written there.
        The tie is one of these: mother, father, daughter, son, sister, brother, wife, husband, engaged, grandmother, grandfather, aunt, uncle, niece, nephew, \
        cousin, relative, friend, enemy, works for. If none of them fits, take the word the passage has for it, such as godfather.
        The words are copied from the passage, exactly and from one place, and they are the ones that say it. A few words are enough.
        Only write what the passage says. Leave out what you only guess, what somebody dreams, asks or denies, and people who only meet, talk or like each other. \
        If the passage ties nobody to anybody, write "none".

        For example, for the passage:
        Ysmay found Captain Rudd on the quay. He had been her father’s oldest friend, and he had stood godfather to her. “Is Orla with you?” he asked. His wife had gone out at noon.
        People:
        Ysmay
        Captain Rudd
        Orla
        you write:
        Captain Rudd | godfather | Ysmay | he had stood godfather to her
        """

    static func question(_ question: TieQuestion) -> String {
        "Passage:\n\(question.passage)\n\nPeople:\n\(question.people.map { $0.joined(separator: ", ") }.joined(separator: "\n"))"
    }

    public func questions(for question: TieQuestion) -> [ModelQuestion] { [Self.ask(question)] }

    private static func ask(_ question: TieQuestion) -> ModelQuestion { ModelQuestion(instructions, about: Self.question(question), mostTokens: mostTokens) }

    public func ties(in question: TieQuestion) async throws -> [SaidTie] {
        if let problem = model.problem(in: question.language) { throw problem }
        return try Self.ties(in: try await model.answer(Self.ask(question)))
    }

    /// Strict on purpose: a line of another shape is ignored.
    static func ties(in answer: String) throws -> [SaidTie] {
        var ties: [SaidTie] = [], understood = 0
        for line in AnswerLines.read(answer) {
            let line = line.drop { !$0.isLetter }
            if line.lowercased().hasPrefix("none") { understood += 1; continue }
            let parts = line.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 4, !parts.contains("") else { continue }
            understood += 1
            ties.append(SaidTie(parts[0], parts[1], parts[2], quote: parts[3]))
        }
        guard understood > 0 else { throw ModelProblem(notUnderstanding: answer) }
        return ties
    }
}
