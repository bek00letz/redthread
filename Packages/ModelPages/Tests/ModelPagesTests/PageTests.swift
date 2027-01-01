import AppKit
import Foundation
import LanguageModels
import OffScreen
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

    private func strip(_ waiting: ReadingAmounts?, _ pressed: @escaping (ModelStrip.Press) -> Void = { _ in }) -> Shown {
        Shown(ModelStrip(ModelStrip.Content(models, Invented.book, waiting), Invented.book, models, onPress: pressed).padding(20), width: 300)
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
        guard case .yeses(let yeses, _) = try await bench.helper.send(.yeses(book: nil)) else { return }
        #expect(yeses.map(\.left) == [Yes.most(shown: 96_412)])

        // The next time there is nothing to ask.
        outcome = nil
        let next = self.strip(ReadingAmounts([.ties: ReadingAmount(chapters: 1, words: 800, questions: 1, tokens: 2_000)], chapters: 1)) { if case .read(let one) = $0 { outcome = one } }
        try next.press("Read 1 chapter")
        try await wait { outcome != nil }
        guard case .read = outcome else { Issue.record("\(String(describing: outcome))"); return }
        #expect(!bench.helper.told.suffix(2).contains("sayYes"))
        #expect(bench.helper.requests.isEmpty, "None of this goes online")
    }

    @Test func notNowIsNoYes() async throws {
        var isCancelled = false
        let consent = Consent(Invented.book, to: Invented.sonnet, for: [.ties], Invented.waiting[.ties]!)
        let page = Shown(ConsentPage(consent, Invented.waiting, models, example: { nil }, onDone: { _ in Issue.record("Nobody said yes") }, onCancel: { isCancelled = true }))
        try page.press("Not now")
        #expect(isCancelled && bench.helper.told.isEmpty)
    }

    /// A yes is asked for each service, and nothing is wanted of one before the other has its own.
    @Test func twoServicesAreTwoQuestions() async throws {
        models.change { $0.add(Invented.small) }
        models.choose(.added(Invented.small.id), for: .names)
        let both = ReadingAmounts([.names: ReadingAmount(chapters: 3, words: 900, questions: 9, tokens: 5_400), .ties: ReadingAmount(chapters: 3, words: 1_000, questions: 3, tokens: 3_200)], chapters: 3)
        #expect(models.amounts(both).map(\.model.service.name) == ["OpenAI", "Anthropic"])
        var outcome: ReadOutcome?
        try strip(both) { if case .read(let one) = $0 { outcome = one } }.press("Read 3 chapters")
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

    /// A yes from before the app asked for facts. The author is told what is new, and asked again only if more goes than they agreed to.
    @Test(arguments: [(5_000, false), (150_000, true)]) func aNewJobIsSaidAndAskedAboutOnlyIfMoreGoes(_ words: Int, _ isAsked: Bool) async throws {
        _ = try await bench.helper.send(.sayYes(book: Invented.book.id, Invented.anthropic, words: 50_000))
        models.remember(Invented.book, Invented.anthropic.address, for: [.names, .ties])
        let waiting = ReadingAmounts([.facts: ReadingAmount(chapters: 2, words: words, questions: 2, tokens: words * 2)], chapters: 2)
        let news = "New since you said yes: what the text says about people and places."
        var outcome: ReadOutcome?
        let shown = strip(waiting) { if case .read(let one) = $0 { outcome = one } }
        #expect(shown.says(news) && !strip(Invented.waiting).says("New since you said yes"))
        try shown.press("Read 2 chapters")
        try await wait { outcome != nil }
        if isAsked {
            guard case .ask(let consent) = outcome else { Issue.record("\(String(describing: outcome))"); return }
            #expect(consent.reason == .more([.facts]) && consent.title == "Go on sending “The Salt Ferry” to Anthropic?")
            #expect(strip(waiting).says(news), "Nothing is agreed to yet")
            outcome = nil
            try Shown(ConsentPage(consent, waiting, models, example: { nil }, onDone: { outcome = $0 }, onCancel: {})).press("Go on")
            try await wait { outcome != nil }
        }
        guard case .read = outcome else { Issue.record("\(String(describing: outcome))"); return }
        #expect(!strip(waiting).says("New since you said yes"))
        #expect(bench.again().new([.facts], Invented.book, Invented.anthropic.address).isEmpty)
    }

    /// Without a yes there is nothing that could be new. The question says it all.
    @Test func whoeverNeverSaidYesIsToldByTheQuestion() {
        let all = ReadingAmounts(Dictionary(uniqueKeysWithValues: ReadingJob.allCases.map { ($0, ReadingAmount(chapters: 2, words: 1_000, questions: 2, tokens: 2_000)) }), chapters: 2)
        #expect(!strip(all).says("New since you said yes"))
        let consent = Consent(Invented.book, to: Invented.sonnet, for: models.amounts(all)[0].jobs, models.amounts(all)[0].amount)
        #expect(consent.purpose == "Claude Sonnet 5.6 would look for who and where is in the book, who is what to whom, and what the text says about people and places, where plain rules miss something.")
        #expect(consent.tokens.contains("The text goes up to four times, twice for names, once for ties and once for facts."))
    }

    @Test func aYesThatCantBeNotedIsNone() async throws {
        bench.helper.isFull = true
        let consent = Consent(Invented.book, to: Invented.sonnet, for: [.ties], Invented.waiting[.ties]!)
        let page = Shown(ConsentPage(consent, Invented.waiting, models, example: { nil }, onDone: { _ in Issue.record("It wasn’t noted") }, onCancel: {}))
        try page.press("Send and read")
        try await wait { page.settle(); return page.says("Check that there is room on the disk") }
    }

    @Test func theExampleIsTheWholeQuestion() async throws {
        let consent = Consent(Invented.book, to: Invented.sonnet, for: [.ties], Invented.waiting[.ties]!)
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

    @Test func afterTwiceAsMuchTheQuestionIsAboutWhatIsLeft() throws {
        let left = ReadingAmounts([.ties: ReadingAmount(chapters: 2, words: 5_000, questions: 2, tokens: 10_800)], chapters: 2)
        let again = try #require(Consent(again: Invented.book, to: Invented.sonnet, hadYes: true, left, models))
        #expect(again.title == "Go on sending “The Salt Ferry” to Anthropic?" && again.words == "About 5,000 words")
        #expect(Consent(again: Invented.book, to: Invented.small, hadYes: true, left, models) == nil, "Nothing goes there")
    }

    /// The panel hears of it without asking.
    @Test func whateverStopsAServiceIsTold() async throws {
        let owner = NSObject()
        var told = 0
        models.observe(owner) { if $0 == .trouble { told += 1 } }
        models.state.note(.noCredit, Invented.anthropic.address, model: "claude-sonnet", book: "book-1")
        try await wait { told == 1 }
        models.goOn(Invented.anthropic.address)
        try await wait { told == 2 }
        models.goOn(Invented.anthropic.address)
        try await Task.sleep(for: .milliseconds(20))
        #expect(told == 2, "Nothing changed")
    }

    @Test func theStripIsAsTallAsItsWords() {
        let view = ModelStripView(), window = OffScreenSeenWindow(NSSize(width: 400, height: 600)), room = NSView()
        window.contentView = room
        room.addSubview(view)
        let width = view.widthAnchor.constraint(equalToConstant: 360)
        NSLayoutConstraint.activate([width, view.topAnchor.constraint(equalTo: room.topAnchor), view.leadingAnchor.constraint(equalTo: room.leadingAnchor)])
        func height(_ wide: CGFloat, _ scale: CGFloat = 1) -> CGFloat {
            width.constant = wide
            view.show(ModelStrip.Content(models, Invented.book, Invented.waiting), Invented.book, models, scale: scale) { _ in }
            // The width comes with one pass, and the height that follows from it with the next. AppKit makes both before it draws.
            for _ in 0..<2 { room.layoutSubtreeIfNeeded() }
            return view.frame.height
        }
        let wide = height(360), narrow = height(180), large = height(360, 2)
        #expect(wide > 40 && narrow > wide && large > wide, "\(wide) \(narrow) \(large)")
        #expect(height(360) == wide)
    }

    @Test func whatWasSentIsAddedUpAndCanBeStopped() async throws {
        _ = try await bench.helper.send(.sayYes(book: "book-1", Invented.anthropic, words: 1_000))
        bench.helper.answer(models: [])
        let key = ServiceKey(Invented.secret, for: Invented.anthropic.address)!
        for chapter in ["a", "b", "b"] {
            _ = try await bench.helper.send(.ask(OnlineQuestion("Who?", about: "Wenna climbed the stairs.", mostTokens: 9), Invented.anthropic, key, model: Invented.sonnet.card, for: Errand(book: "book-1", job: "ties", chapters: [chapter])))
        }
        models.remember(Invented.book, Invented.anthropic.address, for: [.names])
        let books = SentBooks(models)
        await books.look()
        let entry = try #require(books.entries?.first)
        #expect(entry.book.title == "The Salt Ferry" && entry.below == "To Anthropic, 12 words so far")
        #expect(entry.lines.map { $0.title(in: entry.book) } == ["Ties between people, 2 chapters"])
        #expect(entry.lines.map(\.below) == ["12 words to claude-sonnet · 4,500 tokens, as the service counted"])
        await books.stop(entry)
        #expect(books.entries?.first?.below == "No longer to Anthropic, 12 words so far")
        guard case .yeses(let yeses, _) = try await bench.helper.send(.yeses(book: nil)) else { return }
        #expect(yeses.isEmpty)
    }

    @Test func lookingAtTheSettingsStartsNothing() async {
        let bench = Bench()
        await SentBooks(bench.models).look()
        #expect(bench.helper.told.isEmpty)
    }

    @Test func settingsAreShortUntilAModelIsAdded() {
        let plain = Shown(ModelsSettings(Bench().models), width: 480)
        #expect(plain.says("Your book is read on this Mac"))
        #expect(plain.spoken.filter { $0.role == .button }.map(\.words) == ["Add a model…"])
        #expect(!plain.spoken.contains { $0.role == .popUpButton })
        let full = Shown(ModelsSettings(models), width: 480)
        #expect(full.spoken.filter { $0.role == .popUpButton }.map(\.words) == ["For everything"] + Job.reading.map(\.name))
        #expect(full.says("More for Claude Sonnet 5.6"))
    }

    /// Whatever is chosen and however large the words are, the menus end where the row ends, as "Stop" and "…" below do.
    @Test(arguments: [1, 26 / 17, 37 / 17]) func theMenusEndWhereTheRowEnds(_ scale: CGFloat) throws {
        let long = AddedModel(OnlineCard(id: "long", name: "tarrow-labs/lamplighter-instruct-extended-thinking-preview-2026-12-14"), at: Invented.copy)
        for (models, choice) in [(Bench(Invented.sonnet).models, ModelChoice.apple), (Bench(long).models, .added(long.id))] {
            models.choose(choice, for: .names)
            let shown = Shown(ModelsSettings(models), scale: scale)
            let menus = shown.spoken.filter { $0.role == .popUpButton }.map(\.frame)
            #expect(menus.count == 1 + Job.reading.count, "\(shown.spoken.map { "\($0.role?.rawValue ?? "") \($0.words)" })")
            let end = shown.window.frame.minX + shown.host.fittingSize.width - 20 - 12
            // Where the page has to scroll, a scroll bar may stand beside the rows.
            let bar = NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
            #expect(Set(menus.map(\.maxX)).count == 1 && menus.allSatisfy { [0, bar].contains(end - $0.maxX) && $0.width <= 200 * 1.6 }, "\(menus) and \(end)")
        }
    }

    /// Whatever the size of the words, a sheet fits on the screen, and its buttons with it.
    @Test func aSheetScrollsBeforeItLeavesTheScreen() {
        let consent = Consent(Invented.book, to: Invented.sonnet, for: [.ties], Invented.waiting[.ties]!)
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
        #expect(models.books.isEmpty)
        models.remember(Invented.book, Invented.anthropic.address, for: [.names])
        models.isCalled(Book(id: "book-1", title: "The Late Ferry"))
        #expect(bench.again().books.mapValues(\.title) == ["book-1": "The Late Ferry"])
    }

    // MARK: What the author has to be told

    private func ask(_ book: Book) async throws -> Consent? {
        var outcome: ReadOutcome?
        try Shown(ModelStrip(ModelStrip.Content(models, book, Invented.waiting), book, models) { if case .read(let one) = $0 { outcome = one } }, width: 300)
            .press("Read \(book.counted(41))")
        try await wait { outcome != nil }
        if case .ask(let consent) = outcome { return consent } else { return nil }
    }

    /// The helper's file is gone or damaged, or another build of the app keeps it apart.
    @Test(arguments: [nil, "[{"]) func aYesThatGotLostIsSaid(_ file: String?) async throws {
        _ = try await bench.helper.send(.sayYes(book: "book-1", Invented.anthropic, words: 96_412))
        #expect(try await ask(Invented.book) == nil, "There is one")
        bench.helper.put(file, "yeses")
        let consent = try #require(try await ask(Invented.book))
        #expect(consent.reason == .lostNote)
        #expect(Shown(ConsentPage(consent, Invented.waiting, models, example: { nil }, onDone: { _ in }, onCancel: {})).says("You said yes to this before"))
        let books = SentBooks(models)
        await books.look()
        #expect(books.missing.count == 1 && books.missing[0].contains("each one asks again"))
        // Whoever took it back knows why they are asked.
        #expect(await models.takeBack("book-1", Invented.anthropic.address))
        #expect(try await ask(Invented.book)?.reason == nil)
    }

    @Test func aCopySaysWhyItAsks() async throws {
        let first = Book(id: "project-1 mark-1", title: "The Salt Ferry"), copy = Book(id: "project-1 mark-2", title: "The Salt Ferry"), other = Book(id: "project-2 mark-3", title: "Else")
        _ = try await bench.helper.send(.sayYes(book: first.id, Invented.anthropic, words: 1_000))
        models.remember(first, Invented.anthropic.address, for: [.names])
        #expect(try await ask(copy)?.reason == .anotherFile)
        #expect(try await ask(other)?.reason == nil)
        #expect(try await ask(first) == nil)
    }

    @Test func aListThatIsCutIsSaidWhereTheListIs() async throws {
        _ = try await bench.helper.send(.sayYes(book: "book-1", Invented.anthropic, words: 1_000))
        bench.helper.put("[{", "sent")
        let books = SentBooks(models)
        await books.look()
        #expect(books.missing == [SentBooks.listIsCut])
        #expect(Shown(ModelsSettings(models, books), width: 480).says("An earlier part of this list couldn’t be read"))
        let entry = try #require(books.entries?.first)
        #expect(Shown(SentPage(entry: entry) {}).says("An earlier part of this list couldn’t be read"))
    }

    @Test func whatMayHaveLeftIsCalledThat() throws {
        var line = Sent(Errand(book: "book-1", job: "ties", chapters: ["a"]), to: Invented.anthropic, model: "lamp", at: Date())
        (line.maybeWords, line.maybeQuestions) = (120, 1)
        #expect(SentLine.all([line])[0].below == "maybe 120 words to lamp")
        (line.words, line.questions) = (392, 2)
        #expect(SentLine.all([line])[0].below == "392 words, and maybe 120 more, to lamp")
        let entry = SentBooks.Entry(book: Invented.book, service: "Anthropic", address: Invented.anthropic.address, isAllowed: true, lines: SentLine.all([line]))
        #expect(Shown(SentPage(entry: entry) {}).says("nobody knows whether they arrived"))
    }

    @Test func aServiceThatCountsWithoutEndIsNoTrouble() {
        var line = Sent(Errand(book: "b", job: "ties"), to: Invented.anthropic, model: "m", at: Date())
        line.used = Used(read: .max, written: .max)
        #expect(!SentLine.all([line, line, line])[0].below.isEmpty)
    }

    @Test func aScriptIsCountedInWhatItIsMadeOf() async throws {
        let play = Book(id: "p", title: "The Ferry", form: .screenplay), consent = Consent(play, to: Invented.sonnet, for: [.ties], ReadingAmount(chapters: 1, words: 90, questions: 1, tokens: 580))
        #expect(!consent.goes.contains("chapter") && consent.goes.hasPrefix("The text of 1 "), "\(consent.goes)")
        #expect(consent.goes.contains(play.counted(1)))
    }
}
