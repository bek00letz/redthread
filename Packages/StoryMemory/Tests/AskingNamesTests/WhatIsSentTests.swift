import AskingNames
import LanguageModels
import ProjectModel
import StoryMemory
import Synchronization
import Testing

/// The author says yes to a number of words, so what is counted before has to be what goes.
struct WhatIsSentTests {
    private final class Listener: LanguageModel {
        let card: ModelCard
        private let first: String, asked = Mutex<[ModelQuestion]>([])
        init(first: String, holds: Int = 100_000) { (self.first, card) = (first, ModelCard(name: "practice", version: "1", holds: holds)) }
        var questions: [ModelQuestion] { asked.withLock { $0 } }
        func problem(in language: LanguageTag?) -> ModelProblem? { nil }
        func answer(_ question: ModelQuestion) async throws -> String {
            asked.withLock { $0.append(question); return $0.count == 1 ? first : "none" }
        }
    }

    private static let passage = "At the top Captain Drewe was waiting for Wenna Tarrow. She told Corin about the letter from Fennick, and Merrin Hale stood on the quay in Port Sennet."

    /// If the first answer names nobody, it is the same to the letter. The more it names, the closer to the same words.
    @Test(arguments: ["none", "person: Captain Drewe", "person: Captain Drewe\nperson: Wenna Tarrow\nperson: Corin", "person: Merrin Hale\nplace: Port Sennet\nperson: Fennick"])
    func bothQuestionsAreCountedBefore(_ first: String) async throws {
        let model = Listener(first: first), asker = NameAsker(model), request = SuggestionRequest(passage: Self.passage, language: "en")
        let before = asker.questions(for: request)
        _ = try await asker.suggest(request)
        #expect(before.count == 2 && model.questions.count == 2)
        #expect(before[0] == model.questions[0])
        if first == "none" { #expect(before == model.questions) }
        let shown = before.reduce(0) { $0 + Asking.words(in: $1.text) }, sent = model.questions.reduce(0) { $0 + Asking.words(in: $1.text) }
        #expect(abs(shown - sent) <= shown / 10, "\(shown) shown and \(sent) sent")
    }

    @Test func aPassageWithNobodyIsOneQuestion() async throws {
        let model = Listener(first: "none"), asker = NameAsker(model), request = SuggestionRequest(passage: "it rained, and the road was long.", language: "en")
        _ = try await asker.suggest(request)
        #expect(asker.questions(for: request) == model.questions)
    }

    /// Apple's holds 4,096, and so does any model nobody knows more about.
    @Test func onlyAModelWithRoomGetsMoreAtOnce() {
        #expect(NameAsker(Listener(first: "", holds: 4_096)).wordsAtOnce == 0)
        #expect(NameAsker(Listener(first: "", holds: 200_000)).wordsAtOnce == 1_000)
    }

    /// The first question has all of them, and the second only those where something was left out.
    @Test func aPassageWithNothingLeftDoesntGoTwice() async throws {
        let passages = [Self.passage, "it rained, and the road was long.", "“Come in,” said Corin."], model = Listener(first: "person: Captain Drewe\nperson: Wenna Tarrow\nperson: Merrin Hale\nplace: Fennick\nplace: Port Sennet")
        let asker = NameAsker(model), request = SuggestionRequest(passages: passages, language: "en")
        _ = try await asker.suggest(request)
        #expect(model.questions.count == 2)
        #expect(model.questions[0].text == "Passage:\n" + passages.joined(separator: "\n"))
        #expect(model.questions[1].text.hasPrefix("Passage:\n\(passages[0])\n\(passages[2])\n\nList: ") && model.questions[1].text.hasSuffix("Words: Corin"))
        #expect(asker.questions(for: request)[0] == model.questions[0])
    }

    /// The author presses Pause while the first answer is on its way. It is paid, so it isn't asked for again.
    @Test func theFirstAnswerIsKeptWhenTheSecondQuestionCantGo() async throws {
        final class Stopping: LanguageModel {
            let card = ModelCard(name: "practice", version: "1"), asked = Mutex<[ModelQuestion]>([]), isPaused = Mutex(true)
            func problem(in language: LanguageTag?) -> ModelProblem? { nil }
            func answer(_ question: ModelQuestion) async throws -> String {
                let isSecond = question.text.contains("Words: ")
                if isSecond, isPaused.withLock({ $0 }) { throw ModelProblem.notAsked }
                asked.withLock { $0.append(question) }
                return isSecond ? "Corin: person" : "person: Wenna Tarrow"
            }
        }
        let model = Stopping(), asker = NameAsker(model), request = SuggestionRequest(passage: Self.passage, language: "en")
        await #expect(throws: ModelProblem.notAsked) { try await asker.suggest(request) }
        model.isPaused.withLock { $0 = false }
        let names = try await asker.suggest(request).names.map(\.written)
        #expect(names == ["Wenna Tarrow", "Corin"])
        #expect(model.asked.withLock { $0.count } == 2)
        // Once it is done, the same words are a new question.
        _ = try await asker.suggest(request)
        #expect(model.asked.withLock { $0.count } == 4)
    }
}
