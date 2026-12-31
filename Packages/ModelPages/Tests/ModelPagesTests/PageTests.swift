import Foundation
import LanguageModels
import OnlineClient
import OnlineModels
import StoryReading
import SwiftUI
import Testing
@testable import ModelPages

/// What the pages do when their buttons are pressed, and what they say to somebody who hears them.
@MainActor struct PageTests {
    private let bench = Bench(Invented.sonnet)
    private var models: Models { bench.models }

    private func strip(_ waiting: ReadingAmounts?, chapters: Int = 41, _ pressed: @escaping (ReadingStrip.Press) -> Void = { _ in }) -> Shown {
        Shown(ReadingStrip(ReadingStrip.Content(models, Invented.book, waiting, chapters: chapters), Invented.book, models, onPress: pressed).padding(20), width: 300)
    }

    @Test func readingAsksFirstAndThenOnlySaysHowMuch() async throws {
        var outcome: ReadOutcome?
        let strip = strip(Invented.waiting) { if case .read(let one) = $0 { outcome = one } }
        #expect(strip.says("Read by Claude Sonnet 5.6") && strip.says("About 96,000 words"))
        try strip.press("Read 41 chapters")
        try await wait { outcome != nil }
        guard case .ask(let consent) = outcome else { Issue.record("\(String(describing: outcome))"); return }
        #expect(consent.title == "Send “The Salt Ferry” to Anthropic?")
        #expect(bench.helper.told == ["yeses"], "Asking for something is no yes")

        outcome = nil
        let page = Shown(ConsentPage(consent, Invented.waiting, models, example: { nil }, onDone: { outcome = $0 }, onCancel: {}))
        #expect(page.says("Your notes, the pinboard, the title and your name are not sent."))
        try page.press("Send and read")
        try await wait { outcome != nil }
        guard case .read = outcome else { Issue.record("\(String(describing: outcome))"); return }
        #expect(bench.helper.told == ["yeses", "sayYes", "yeses", "readOn"])
        guard case .yeses(let yeses) = try await bench.helper.send(.yeses(book: nil)) else { return }
        #expect(yeses.map(\.left) == [Yes.most(shown: 96_412)])

        // The next time there is nothing to ask.
        outcome = nil
        let next = self.strip(ReadingAmounts(ties: ReadingAmount(chapters: 1, words: 800, questions: 1), chapters: 1)) { if case .read(let one) = $0 { outcome = one } }
        try next.press("Read 1 new or changed chapter")
        try await wait { outcome != nil }
        guard case .read = outcome else { Issue.record("\(String(describing: outcome))"); return }
        #expect(!bench.helper.told.suffix(2).contains("sayYes"))
        #expect(bench.helper.requests.isEmpty, "None of this goes online")
    }

    @Test func notNowIsNoYes() async throws {
        var isCancelled = false
        let consent = Consent(Invented.book, to: Invented.sonnet, for: [.ties], Invented.waiting.ties!)
        let page = Shown(ConsentPage(consent, Invented.waiting, models, example: { nil }, onDone: { _ in Issue.record("Nobody said yes") }, onCancel: { isCancelled = true }))
        try page.press("Not now")
        #expect(isCancelled && bench.helper.told.isEmpty)
    }

    /// A yes is asked for each service, and nothing is wanted of one before the other has its own.
    @Test func twoServicesAreTwoQuestions() async throws {
        models.change { $0.add(Invented.small) }
        models.choose(.added(Invented.small.id), for: .names)
        let both = ReadingAmounts(names: ReadingAmount(chapters: 3, words: 900, questions: 9), ties: ReadingAmount(chapters: 3, words: 1_000, questions: 3), chapters: 3)
        #expect(models.amounts(both).map(\.model.service.name) == ["OpenAI", "Anthropic"])
        var outcome: ReadOutcome?
        try strip(both) { if case .read(let one) = $0 { outcome = one } }.press("Read 3 new or changed chapters")
        for name in ["OpenAI", "Anthropic"] {
            try await wait { outcome != nil }
            guard case .ask(let consent) = outcome else { Issue.record("\(String(describing: outcome))"); return }
            #expect(consent.service.name == name)
            #expect(!bench.helper.told.contains("readOn"))
            outcome = nil
            try Shown(ConsentPage(consent, both, models, example: { nil }, onDone: { outcome = $0 }, onCancel: {})).press("Send and read")
        }
        try await wait { outcome != nil }
        guard case .read = outcome else { Issue.record("\(String(describing: outcome))"); return }
        // With one service for both it is one question about all of it.
        models.choose(nil, for: .names)
        #expect(models.amounts(both).map(\.amount.words) == [1_900])
    }

    @Test func aYesThatCantBeNotedIsNone() async throws {
        bench.helper.isFull = true
        let consent = Consent(Invented.book, to: Invented.sonnet, for: [.ties], Invented.waiting.ties!)
        let page = Shown(ConsentPage(consent, Invented.waiting, models, example: { nil }, onDone: { _ in Issue.record("It wasn’t noted") }, onCancel: {}))
        try page.press("Send and read")
        try await wait { page.settle(); return page.says("Check that there is room on the disk") }
    }

    @Test func theExampleIsTheWholeQuestion() async throws {
        let consent = Consent(Invented.book, to: Invented.sonnet, for: [.ties], Invented.waiting.ties!)
        let page = Shown(ConsentPage(consent, Invented.waiting, models, example: { ModelQuestion("Say who is there.", about: "Wenna climbed the stairs.", mostTokens: 9) }, onDone: { _ in }, onCancel: {}))
        try page.press("See what is sent")
        try await wait { page.settle(); return page.says("Say who is there.") }
        #expect(page.says("Wenna climbed the stairs."))
    }

    @Test func whatStoppedIsSaidWithWhatHelps() throws {
        func steps(_ problem: OnlineProblem) -> [String] {
            models.goOn(Invented.anthropic.address)
            models.state.note(problem, Invented.anthropic.address, model: "claude-sonnet", book: "book-1")
            let shown = strip(Invented.waiting)
            #expect(shown.says(problem.words(Invented.anthropic, model: "Claude Sonnet 5.6").text))
            #expect(!shown.says("Read 41 chapters"), "One thing at a time")
            return shown.spoken.filter { $0.role == .button || $0.role == .link }.map(\.words)
        }
        #expect(steps(.wrongKey).contains("Another key…"))
        #expect(steps(.noCredit).contains("Go on") && steps(.noCredit).contains("Open their site"))
        #expect(steps(.amountReached).contains("Ask me again…"))
        #expect(!steps(.offline).contains("Go on"), "It goes on by itself")
        // Another book has its own yes, and shares the key.
        #expect(models.trouble(in: "book-2")?.model == Invented.sonnet)
        _ = steps(.noYes)
        #expect(models.trouble(in: "book-2") == nil)
    }

    @Test func whatWasSentIsAddedUpAndCanBeStopped() async throws {
        _ = try await bench.helper.send(.sayYes(book: "book-1", Invented.anthropic, words: 1_000))
        bench.helper.answer(models: [])
        let key = ServiceKey(Invented.secret, for: Invented.anthropic.address)!
        for chapter in ["a", "b", "b"] {
            _ = try await bench.helper.send(.ask(OnlineQuestion("Who?", about: "Wenna climbed the stairs.", mostTokens: 9), Invented.anthropic, key, model: Invented.sonnet.card, for: Errand(book: "book-1", job: "ties", chapters: [chapter])))
        }
        models.remember(Invented.book)
        let books = SentBooks(models)
        await books.look()
        let entry = try #require(books.entries?.first)
        #expect(entry.book.title == "The Salt Ferry" && entry.below == "To Anthropic, 12 words so far")
        #expect(entry.lines.map(\.title) == ["Ties between people, 2 chapters"])
        #expect(entry.lines.map(\.below) == ["12 words to claude-sonnet · 4,500 tokens, as the service counted"])
        await books.stop(entry)
        #expect(books.entries?.first?.below == "No longer to Anthropic, 12 words so far")
        guard case .yeses(let yeses) = try await bench.helper.send(.yeses(book: nil)) else { return }
        #expect(yeses.isEmpty)
    }

    @Test func settingsAreShortUntilAModelIsAdded() {
        let plain = Shown(ModelsSettings(Bench().models), width: 480)
        #expect(plain.says("Your book is read on this Mac"))
        #expect(plain.spoken.filter { $0.role == .button }.map(\.words) == ["Add a model…"])
        #expect(!plain.spoken.contains { $0.role == .popUpButton })
        let full = Shown(ModelsSettings(models), width: 480)
        #expect(full.spoken.filter { $0.role == .popUpButton }.map(\.words) == ["For everything", "Names", "Ties between people"])
        #expect(full.says("More for Claude Sonnet 5.6"))
    }

    /// Whatever the size of the words, a sheet fits on the screen, and its buttons with it.
    @Test func aSheetScrollsBeforeItLeavesTheScreen() {
        let consent = Consent(Invented.book, to: Invented.sonnet, for: [.ties], Invented.waiting.ties!)
        func height(_ scale: CGFloat) -> CGFloat {
            Shown(ConsentPage(consent, Invented.waiting, models, example: { nil }, onDone: { _ in }, onCancel: {}).environment(\.mostHeight, 700), scale: scale).host.fittingSize.height
        }
        #expect(height(1) < 600)
        #expect(height(37 / 17) > 600 && height(37 / 17) <= 700)
    }

    @Test func aLongNameIsCutInTheStripAndReadInFull() {
        var choices = ModelChoices()
        choices.add(AddedModel(OnlineCard(id: "x", name: "tarrow-labs/lamplighter-instruct-extended-2026-12-14"), at: Invented.copy))
        #expect(choices.line(longest: 22) == "Read by tarrow\u{2011}labs\u{2060}…\u{2060}2026\u{2011}12\u{2011}14")
        #expect(choices.line.hasSuffix("lamplighter-instruct-extended-2026-12-14"))
    }

    @Test func aBookThatWasNeverSentIsWrittenDownNowhere() {
        models.isCalled(Invented.book)
        #expect(models.titles.isEmpty)
        models.remember(Invented.book)
        models.isCalled(Book(id: "book-1", title: "The Late Ferry"))
        #expect(bench.again().titles == ["book-1": "The Late Ferry"])
    }
}
