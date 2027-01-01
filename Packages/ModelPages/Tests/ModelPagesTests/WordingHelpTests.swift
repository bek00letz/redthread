import Foundation
import InventedText
import LanguageModels
import OnlineClient
import OnlineModels
import ProjectFile
import ProjectModel
import ProjectSession
import StoryReading
import Synchronization
import Testing
import Wording
@testable import ModelPages

/// From the click to the change, with an invented service behind the real helper.
@MainActor @Suite(.serialized) final class WordingHelpTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "wording-\(UUID().uuidString)", directoryHint: .isDirectory)
    deinit { try? FileManager.default.removeItem(at: root) }

    private static let text = "The bell rang. Ysmay went down and went to the quay. Nobody came.", selected = "Ysmay went down and went to the quay."
    private static let far = "Brannoch had buried the lantern under the chapel."
    private static let help = #"wrong | “Went” is there twice.\nversion | Ysmay went down to the quay.\nversion | Ysmay and Brannoch went down."#

    /// A model that gives one answer, in place of Apple's.
    private final class Plain: LanguageModel {
        let card = ModelCard(name: "plain", version: "1")
        private let answer: String, trouble: ModelProblem?
        private let count = Mutex(0)
        init(_ answer: String, trouble: ModelProblem? = nil) { (self.answer, self.trouble) = (answer.replacing("\\n", with: "\n"), trouble) }
        var asked: Int { count.withLock { $0 } }
        func problem(in language: LanguageTag?) -> ModelProblem? { trouble }
        func answer(_ question: ModelQuestion) async throws -> String {
            count.withLock { $0 += 1 }
            return answer
        }
    }

    private func session() throws -> (ProjectSession, SectionID) {
        try FileManager.default.createDirectory(at: root.appending(path: "Work"), withIntermediateDirectories: true)
        var ids = IdentityMaker(InventedText.Dice(4)), project = Project(id: ids.make(), title: "Trial")
        let id = try project.addSection(role: .chapter, ids: &ids)
        try project.setSection(ProjectSection(header: project.sections[id]!.header, opening: [Self.text, "It rained.", Self.far].map { TextBlock(id: ids.make(), text: ExactString($0)) }))
        var package = ProjectPackage(project: project)
        let place = root.appending(path: "Book.project", directoryHint: .isDirectory)
        try package.save(to: place)
        return (ProjectSession(try OpenedProject.open(place, folders: WorkFolders(root: root.appending(path: "Work", directoryHint: .isDirectory), fileExtension: "project"))), id)
    }

    private func bench(_ answer: String = help) async throws -> Bench {
        let bench = Bench(Invented.sonnet, offersWording: true)
        try await bench.keys.keep(#require(ServiceKey(Invented.secret, for: Invented.anthropic.address)))
        bench.helper.answer(models: ["claude-sonnet"], answer)
        return bench
    }

    private func ask(_ help: WordingHelp, _ id: SectionID, _ words: String = selected) async throws {
        help.ask(about: try #require(Range((Self.text as NSString).range(of: words))), in: id)
        try await settle(help)
    }

    private func settle(_ help: WordingHelp) async throws { try await wait { if case .asking = help.state { false } else { true } } }

    /// What the page does when its button is pressed.
    private func sayYes(_ consent: Consent, _ bench: Bench, _ help: WordingHelp) async throws {
        var isDone = false
        let page = Shown(ConsentPage(consent, ReadingAmounts([:], chapters: 0), bench.models, example: { help.question }, onDone: {
            help.answered($0)
            isDone = true
        }, onCancel: {}))
        try page.press("Send and ask")
        try await wait { isDone }
        try await settle(help)
    }

    @Test func nothingLeavesWithoutAYesAndThenOnlyTheWords() async throws {
        let bench = try await bench(), (session, id) = try session(), help = WordingHelp(bench.models, session) { ["Ysmay", "Brannoch"] }
        #expect(help.state == nil && bench.helper.told.isEmpty)
        try await ask(help, id)
        guard case .needsYes(let consent) = help.state else { Issue.record("\(String(describing: help.state))"); return }
        #expect(bench.helper.requests.isEmpty)
        #expect(consent.title == "Send these words to Anthropic?" && consent.why == nil && consent.amount.words < 120)

        try await sayYes(consent, bench, help)
        guard case .help(let remark, let versions, _) = help.state else { Issue.record("\(String(describing: help.state))"); return }
        #expect(remark == "“Went” is there twice." && versions.map(\.text) == ["Ysmay went down to the quay."], "The one with Brannoch isn't shown")
        let sent = String(decoding: try #require(bench.helper.requests.last?.httpBody), as: UTF8.self)
        #expect(sent.contains("Ysmay went down and went to the quay.") && !sent.contains("lantern") && !sent.contains("Trial") && !sent.contains("Brannoch"))

        // The second time nobody is asked anything.
        try await ask(help, id)
        guard case .help = help.state else { Issue.record("\(String(describing: help.state))"); return }
        #expect(bench.helper.told.suffix(3) == ["yeses", "alsoThese", "ask"])
        let lines = await bench.helper.sent
        #expect(lines.map(\.errand.job) == ["wording"] && lines[0].questions == 2)
        #expect(SentLine.all(lines)[0].title(in: Invented.book) == "Help with wording")
    }

    /// The author agreed to a few words. Their chapters are another question.
    @Test func aYesForWordsIsNoneForChapters() async throws {
        let bench = try await bench(), (session, id) = try session(), help = WordingHelp(bench.models, session) { [] }
        try await ask(help, id)
        guard case .needsYes(let consent) = help.state else { Issue.record("\(String(describing: help.state))"); return }
        try await sayYes(consent, bench, help)
        let book = Book(id: session.bookFile.id, title: "Trial")
        var outcome: ReadOutcome?
        let content = ModelStrip.Content(bench.models, book, Invented.waiting)
        #expect(content.news == nil)
        try Shown(ModelStrip(content, book, bench.models) { if case .read(let one) = $0 { outcome = one } }).press("Read 41 chapters")
        try await wait { outcome != nil }
        guard case .ask(let chapters) = outcome else { Issue.record("\(String(describing: outcome))"); return }
        #expect(chapters.title == "Send “Trial” to Anthropic?" && chapters.why == nil)

        let books = SentBooks(bench.models)
        await books.look()
        #expect(books.entries?.first?.below.hasPrefix("Only words you ask about, to Anthropic, ") == true && books.entries?.first?.book.title == "Trial")
    }

    /// The yes to the book is a yes to these words as well. Once they are told that they go too.
    @Test func aYesForTheBookIsEnoughAndSaysSoOnce() async throws {
        let bench = try await bench(), (session, id) = try session(), help = WordingHelp(bench.models, session) { [] }
        _ = try await bench.helper.send(.sayYes(book: session.bookFile.id, Invented.anthropic, words: 1_000))
        bench.models.remember(Book(id: session.bookFile.id, title: "Trial"), Invented.anthropic.address, for: [.names, .ties, .facts])
        try await ask(help, id)
        guard case .isNew(let model) = help.state else { Issue.record("\(String(describing: help.state))"); return }
        #expect(model == Invented.sonnet && bench.helper.requests.isEmpty)
        help.goOn()
        try await settle(help)
        guard case .help = help.state else { Issue.record("\(String(describing: help.state))"); return }
        try await ask(help, id)
        guard case .help = help.state else { Issue.record("\(String(describing: help.state))"); return }
        #expect(await bench.helper.yeses.map(\.left) == [2_000], "Nothing is taken from the reading")
    }

    @Test func takingOneIsOneChangeAndOneUndo() async throws {
        let bench = try await bench(), (session, id) = try session(), help = WordingHelp(bench.models, session) { [] }, before = session.project
        _ = try await bench.helper.send(.sayYes(book: session.bookFile.id, Invented.anthropic, words: 10, only: "wording"))
        bench.models.remember(Book(id: session.bookFile.id, title: "Trial"), Invented.anthropic.address, for: [.wording])
        try await ask(help, id)
        guard case .help(_, let versions, _) = help.state else { Issue.record("\(String(describing: help.state))"); return }
        #expect(session.project == before, "Nothing changes without a click")
        #expect(help.take(versions[0]) && help.state == nil)
        #expect(session.project.sections[id]?.plainText.hasPrefix("The bell rang. Ysmay went down to the quay. Nobody came.") == true)
        #expect(session.undo() && session.project == before)

        // The author goes on writing while it stands there.
        try await ask(help, id)
        guard case .help(_, let again, _) = help.state else { Issue.record("\(String(describing: help.state))"); return }
        try session.change("Typing") { project, _ in
            _ = try project.rename([.init(.block(project.sections[id]!.blocks[0].id), was: ExactString(Self.text), parts: [.init(0..<3, "A")])])
            return nil
        }
        let now = session.project
        #expect(!help.take(again[0]) && session.project == now)
        guard case .changed = help.state else { Issue.record("\(String(describing: help.state))"); return }
    }

    @Test func aModelOnThisMacIsAskedAtOnce() async throws {
        let apple = Plain(Self.help), bench = Bench(apple: SharedModel(apple), offersWording: true), (session, id) = try session()
        let help = WordingHelp(bench.models, session) { ["Brannoch"] }
        try await ask(help, id)
        guard case .help(_, let versions, let name) = help.state else { Issue.record("\(String(describing: help.state))"); return }
        #expect(versions.count == 1 && name == "Apple’s model" && bench.helper.told.isEmpty && bench.models.books.isEmpty)
    }

    @Test func aGoodSentenceIsSaidToBeGoodAndAWeakModelToBeWeak() async throws {
        let (session, id) = try session()
        let fine = WordingHelp(Bench(apple: SharedModel(Plain("fine"))).models, session) { [] }
        try await ask(fine, id)
        guard case .nothingWrong = fine.state else { Issue.record("\(String(describing: fine.state))"); return }
        let weak = WordingHelp(Bench(apple: SharedModel(Plain(#"wrong | It is dull.\nversion | Oswin flew."#))).models, session) { [] }
        try await ask(weak, id)
        guard case .tooWeak("It is dull.", by: "Apple’s model") = weak.state else { Issue.record("\(String(describing: weak.state))"); return }
    }

    @Test func whatCantBeHelpedIsSaidAndNobodyIsAsked() async throws {
        let (session, id) = try session(), apple = Plain("fine"), help = WordingHelp(Bench(apple: SharedModel(apple)).models, session) { [] }
        help.ask(about: 3..<3, in: id)
        guard case .unsuited(.nothing) = help.state else { Issue.record("\(String(describing: help.state))"); return }
        #expect(apple.asked == 0)

        for (models, words) in [
            (Bench(hasApple: false).models, "needs a model"), (Bench(apple: SharedModel(Plain("", trouble: .switchedOff))).models, "switched off"),
            (Bench(apple: SharedModel(Plain("", trouble: .unsupportedLanguage))).models, "doesn’t know English"),
        ] {
            let help = WordingHelp(models, session) { [] }
            try await ask(help, id)
            guard case .noModel(let said) = help.state else { Issue.record("\(String(describing: help.state))"); return }
            #expect(said.contains(words), "\(said)")
        }
    }

    @Test func aProblemSaysWhatHelpsAndGoOnTriesAgain() async throws {
        let bench = try await bench(), (session, id) = try session(), help = WordingHelp(bench.models, session) { [] }
        _ = try await bench.helper.send(.sayYes(book: session.bookFile.id, Invented.anthropic, words: 10, only: "wording"))
        bench.models.remember(Book(id: session.bookFile.id, title: "Trial"), Invented.anthropic.address, for: [.wording])
        bench.helper.refuse(529, "overloaded_error")
        try await ask(help, id)
        guard case .problem(let text, let steps, _) = help.state else { Issue.record("\(String(describing: help.state))"); return }
        #expect(text == "Anthropic is busy. Wait a moment, then choose Go on." && steps.contains(.goOn))
        bench.helper.answer(models: ["claude-sonnet"], Self.help)
        help.goOn()
        try await settle(help)
        guard case .help = help.state else { Issue.record("\(String(describing: help.state))"); return }
    }

    @Test func whoeverClosesItHearsNothingMore() async throws {
        let bench = try await bench(), (session, id) = try session(), help = WordingHelp(bench.models, session) { [] }
        _ = try await bench.helper.send(.sayYes(book: session.bookFile.id, Invented.anthropic, words: 10, only: "wording"))
        bench.models.remember(Book(id: session.bookFile.id, title: "Trial"), Invented.anthropic.address, for: [.wording])
        bench.helper.isHeld = true
        help.ask(about: 15..<52, in: id)
        try await wait { !bench.helper.requests.isEmpty }
        help.close()
        bench.helper.isHeld = false
        try await Task.sleep(for: .milliseconds(100))
        #expect(help.state == nil)
    }

    @Test func itHasAModelOfItsOwnAndOlderBuildsCanStillReadTheRest() throws {
        let bench = Bench(Invented.sonnet, Invented.small, offersWording: true), models = bench.models
        models.choose(.added(Invented.small.id), for: .wording)
        #expect(models.choices.doing(.wording) == .added(Invented.small.id) && models.choices.reading == [Invented.sonnet] && !models.choices.line.contains("GPT"))
        #expect(bench.again().choices.doing(.wording) == .added(Invented.small.id))
        models.remember(Invented.book, Invented.openAI.address, for: [.wording])

        // As the builds before this one read what was written.
        struct OldChoices: Decodable { var added: [AddedModel], everything: ModelChoice, jobs: [ReadingJob: ModelChoice] }
        struct OldBook: Decodable { var title: String, form: String, yeses: Set<ServiceAddress>, jobs: [ServiceAddress: Set<ReadingJob>]? }
        let choices = try #require(bench.defaults.data(forKey: "Models")), books = try #require(bench.defaults.data(forKey: "ModelsBooks"))
        #expect(try JSONDecoder().decode(OldChoices.self, from: choices).added.count == 2)
        #expect(try JSONDecoder().decode([String: OldBook].self, from: books)["book-1"]?.yeses == [])
        #expect(Job.reading.compactMap(\.reading) == ReadingJob.allCases)
    }

    @Test func settingsHaveItOnceTheAppOffersIt() {
        func menus(_ models: Models) -> [String] { Shown(ModelsSettings(models), width: 480).spoken.filter { $0.role == .popUpButton }.map(\.words) }
        #expect(!menus(Bench(Invented.sonnet).models).contains("Help with wording"))
        #expect(menus(Bench(Invented.sonnet, offersWording: true).models).contains("Help with wording"))
    }
}
