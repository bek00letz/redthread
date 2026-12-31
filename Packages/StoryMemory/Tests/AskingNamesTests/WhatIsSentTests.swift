import AskingNames
import LanguageModels
import ProjectModel
import StoryMemory
import Synchronization
import Testing

/// The author says yes to a number of words, so what is counted before has to be what goes.
struct WhatIsSentTests {
    private final class Listener: LanguageModel {
        let card = ModelCard(name: "practice", version: "1", holds: 100_000)
        private let first: String, asked = Mutex<[String]>([])
        init(first: String) { self.first = first }
        var texts: [String] { asked.withLock { $0 } }
        func problem(in language: LanguageTag?) -> ModelProblem? { nil }
        func answer(_ question: ModelQuestion) async throws -> String {
            asked.withLock { $0.append(question.text); return $0.count == 1 ? first : "none" }
        }
    }

    private static let passage = "At the top Captain Drewe was waiting for Wenna Tarrow. She told Corin about the letter from Fennick, and Merrin Hale stood on the quay in Port Sennet."

    /// If the first answer names nobody, it is the same to the letter. The more it names, the closer to the same words.
    @Test(arguments: ["none", "person: Captain Drewe", "person: Captain Drewe\nperson: Wenna Tarrow\nperson: Corin", "person: Merrin Hale\nplace: Port Sennet\nperson: Fennick"])
    func bothQuestionsAreCountedBefore(_ first: String) async throws {
        let model = Listener(first: first), asker = NameAsker(model), request = SuggestionRequest(passage: Self.passage, language: "en")
        let texts = asker.texts(for: request)
        _ = try await asker.suggest(request)
        #expect(texts.count == 2 && model.texts.count == 2)
        #expect(texts[0] == model.texts[0])
        if first == "none" { #expect(texts == model.texts) }
        let shown = texts.reduce(0) { $0 + Asking.words(in: $1) }, sent = model.texts.reduce(0) { $0 + Asking.words(in: $1) }
        #expect(abs(shown - sent) <= shown / 10, "\(shown) shown and \(sent) sent")
    }

    @Test func aPassageWithNobodyIsOneQuestion() async throws {
        let model = Listener(first: "none"), asker = NameAsker(model), request = SuggestionRequest(passage: "it rained, and the road was long.", language: "en")
        _ = try await asker.suggest(request)
        #expect(asker.texts(for: request) == model.texts)
    }
}
