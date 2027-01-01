import AppKit
import LanguageModels
import OnlineClient
import InventedText
import OnlineModels
import ProjectEditor
import ProjectFile
import ProjectModel
import ProjectSession
import StoryReading
import SwiftUI
import Testing
@testable import ModelPages

/// Pictures for looking at, only when a folder for them is named.
@Suite("Pictures of the models’ pages", .enabled(if: ProcessInfo.processInfo.environment["BOARD_PICTURES"] != nil), .serialized) @MainActor
struct Pictures {
    private static let long = AddedModel(OnlineCard(id: "long", name: "tarrow-labs/lamplighter-instruct-extended-thinking-preview-2026-12-14"), at: Invented.copy, isGoodForChapters: false)

    /// Adding a model empties itself as soon as its page goes, and the next picture is of the same one.
    private static var kept: [Shown] = []

    /// Light and dark, each on the ground it has in the app.
    private func keep(_ name: String, width: CGFloat? = nil, isPanel: Bool = false, scale: CGFloat = 1, _ page: () -> some View) throws {
        let folder = try #require(ProcessInfo.processInfo.environment["BOARD_PICTURES"])
        for (look, word) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
            let ground = Color(nsColor: isPanel ? RowLook.tint : .windowBackgroundColor)
            let shown = Shown(page().background(ground), width: width, look, scale: scale)
            Self.kept.append(shown)
            try shown.draw("built-\(name)-\(word)", in: folder)
        }
    }

    private func adding(_ bench: Bench, _ service: Service? = Invented.anthropic, _ prepare: (PretendHelper) -> Void) async throws -> Adding {
        let adding = Adding(bench.models) {}
        prepare(bench.helper)
        adding.choose(service)
        if service == nil { (adding.name, adding.address) = ("Tarrow Models", "https://models.example/v1") }
        adding.key = Invented.secret
        adding.go()
        try await wait { switch adding.check { case .works, .problem: true; default: false } }
        return adding
    }

    @Test func addingAModel() async throws {
        let bench = Bench()
        try keep("1-add-a-model") { AddModelPage(Adding(bench.models) {}) }
        let empty = Adding(bench.models) {}
        empty.choose(Invented.anthropic)
        try keep("2-key-empty") { AddModelPage(empty) }
        let other = Adding(bench.models) {}
        other.choose(nil)
        try keep("2-another-service") { AddModelPage(other) }
        let works = try await adding(bench) { $0.answer(models: ["Claude Sonnet 5.6", "Claude Opus 5.6"]) }
        try keep("2-key-works") { AddModelPage(works) }
        let another = Adding(bench.models) {}
        another.choose(Invented.openAI)
        another.key = "sk-ant-invented"
        try keep("2-key-of-another-service") { AddModelPage(another) }
        let wrong = try await adding(bench) { $0.refuse(401) }
        try keep("2-key-wrong") { AddModelPage(wrong) }
        let poor = try await adding(bench) { $0.refuse(402, "billing_error") }
        try keep("2-no-credit") { AddModelPage(poor) }
        let offline = try await adding(bench) { $0.answer { _ in throw URLError(.notConnectedToInternet) } }
        try keep("2-offline") { AddModelPage(offline) }
        let many = try await adding(bench, nil) { helper in
            let list = ([Self.long.name] + (1..<40).map { "lamp-\($0)" }).map { #"{"id":"\#($0)"}"# }.joined(separator: ",")
            let message = #"{"choices":[{"message":{"content":"Corin | brother | Wenna | he said so"},"finish_reason":"stop"}]}"#
            helper.answer { ($0.httpMethod == "GET" ? #"{"data":[\#(list)]}"# : message).isEmpty ? (500, "") : (200, $0.httpMethod == "GET" ? #"{"data":[\#(list)]}"# : message) }
        }
        try keep("2-forty-models-long-name") { AddModelPage(many) }
        try keep("2-key-works-larger-text", scale: 26 / 17) { AddModelPage(works) }
    }

    @Test func aProgramOnThisMac() async throws {
        let bench = Bench()
        func models(isThere: Bool = true) -> Models {
            Models(helper: bench.helper, keys: bench.keys, apple: Invented.apple, programs: Programs(memory: 16 << 30, isThere: { _ in isThere }, open: { _ in true }), defaults: bench.defaults)
        }
        let list = [("lamp:8b", 5_200_000_000, ""), ("lamp:14b", 9_300_000_000, ""), ("huge:30b", 19_000_000_000, ""), ("lamp:400b-cloud", 384, #","remote_host":"https://ollama.com:443""#)]
            .map { #"{"name":"\#($0)","size":\#($1)\#($2)}"# }.joined(separator: ",")
        let studio = #"{"type":"llm","key":"tarrow/lamp-8b","display_name":"Lamp 8B","size_bytes":4600000000,"max_context_length":131072}"#
        bench.helper.answer { request in
            (200, request.httpMethod == "GET" ? "{\"models\":[\(request.url!.path() == "/api/tags" ? list : studio)]}" : #"{"message":{"content":"\#(Invented.good)"},"done":true,"done_reason":"stop"}"#)
        }
        func looked(_ models: Models) async throws -> Adding {
            let adding = Adding(models) {}, looking = Task { await adding.lookAround() }
            try await wait { adding.programs.allSatisfy { $0.standing != .looking } }
            looking.cancel()
            return adding
        }
        let open = try await looked(models())
        try keep("1-add-a-model-programs") { AddModelPage(open) }
        try keep("1-add-a-model-programs-largest-text", scale: 37 / 17) { AddModelPage(open) }
        for service in Service.onThisMac {
            let adding = try await looked(models())
            adding.press(service)
            try keep("2-\(service.name)") { AddModelPage(adding) }
            guard adding.found.count > 2 else { continue }
            adding.choose(adding.found[2].id)
            try keep("2-\(service.name)-too-big") { AddModelPage(adding) }
        }
        bench.helper.answer { _ in throw URLError(.cannotConnectToHost) }
        let closed = try await looked(models()), missing = try await looked(models(isThere: false))
        try keep("1-add-a-model-programs-closed") { AddModelPage(closed) }
        try keep("1-add-a-model-programs-missing") { AddModelPage(missing) }
        let model = AddedModel(OnlineCard(id: "lamp:8b", place: .thisMac), at: Service.onThisMac[0]), reading = Bench(model).models
        reading.state.note(.notOpen, model.service.address, model: model.card.id, book: "book-1")
        try keep("5-not-open", width: 300, isPanel: true) { ModelStrip(ModelStrip.Content(reading, Invented.book, nil), Invented.book, reading) { _ in }.padding(20) }
        try keep("4-settings-on-this-mac") { ModelsSettings(reading) }
    }

    @Test func theQuestion() throws {
        let models = Bench(Invented.sonnet).models, consent = Consent(Invented.book, to: Invented.sonnet, for: [.ties], Invented.waiting[.ties]!)
        func page(_ consent: Consent, showing question: ModelQuestion? = nil, problem: OnlineProblem? = nil) -> ConsentPage {
            ConsentPage(consent, Invented.waiting, models, example: { nil }, showing: question, problem: problem, onDone: { _ in }, onCancel: {})
        }
        try keep("3-the-yes") { page(consent) }
        try keep("3-the-yes-unknown-service-long-name") {
            page(Consent(Book(id: "b", title: "The Salt Ferry, or What the Tide Left on the Steps of Marrow End"), to: Self.long, for: [.names, .ties], Invented.waiting[.ties]!), problem: .notNoted)
        }
        try keep("3-the-yes-google") { page(Consent(Invented.book, to: AddedModel(OnlineCard(id: "models/gemini-9-lamp"), at: Invented.google), for: [.ties], Invented.waiting[.ties]!)) }
        var again = consent
        again.reason = .anotherFile
        try keep("3-the-yes-for-a-copy") { page(again) }
        try keep("3-the-yes-largest-text", scale: 37 / 17) { page(consent) }
        let question = ModelQuestion("You read fiction. You get a passage and the people in it.\nSay how they are tied to each other.", about: "Passage:\n\(TryOut.page)\n\nPeople:\nWenna Tarrow, Wenna\nCorin", mostTokens: 9)
        try keep("3-what-is-sent") { page(consent, showing: question) }
    }

    @Test func settings() async throws {
        try keep("4-settings-nothing-added") { ModelsSettings(Bench().models) }
        let bench = Bench(Invented.sonnet, Self.long), models = bench.models
        models.choose(.apple, for: .names)
        bench.helper.answer(models: [])
        let key = ServiceKey(Invented.secret, for: Invented.anthropic.address)!
        for (book, title) in [("book-1", "The Salt Ferry"), ("book-2", "Three Bells")] {
            _ = try await bench.helper.send(.sayYes(book: book, Invented.anthropic, words: 100_000))
            models.remember(Book(id: book, title: title), Invented.anthropic.address, for: [.names, .ties])
        }
        for (job, chapters) in [("ties", 41), ("names", 3)] {
            for chapter in 0..<chapters {
                let text = Array(repeating: "Wenna climbed the stairs.", count: 580).joined(separator: " ")
                _ = try await bench.helper.send(.ask(OnlineQuestion("Who?", about: text, mostTokens: 9), Invented.anthropic, key, model: Invented.sonnet.card, for: Errand(book: "book-1", job: job, chapters: ["\(chapter)"])))
            }
        }
        _ = try await bench.helper.send(.takeBack(book: "book-2", Invented.anthropic.address))
        let books = SentBooks(models)
        await books.look()
        try keep("4-settings") { ModelsSettings(models, books) }
        try keep("4-settings-larger-text", scale: 26 / 17) { ModelsSettings(models, books) }
        try keep("4-settings-largest-text", scale: 37 / 17) { ModelsSettings(models, books) }
        let long = Bench(Self.long).models
        for job in Job.allCases { long.choose(.added(Self.long.id), for: job) }
        try keep("4-settings-long-names") { ModelsSettings(long) }
        let entry = try #require(books.entries?.first { !$0.lines.isEmpty })
        try keep("4-what-was-sent") { SentPage(entry: entry) {} }
        var cut = entry
        cut.isWhole = false
        cut.lines[0].maybeWords = 2_320
        try keep("4-what-was-sent-maybe") { SentPage(entry: cut) {} }
        var none = entry
        none.lines = []
        try keep("4-what-was-sent-nothing") { SentPage(entry: none) {} }
    }

    @Test func whereTheReadingIs() throws {
        func strip(_ bench: Bench, _ waiting: ReadingAmounts?, _ problem: OnlineProblem? = nil, _ model: AddedModel = Invented.sonnet) -> some View {
            if let problem { bench.models.state.note(problem, model.service.address, model: model.card.id, book: "book-1") }
            return VStack(alignment: .leading, spacing: 12) {
                Text("People and places").font(.headline)
                ModelStrip(ModelStrip.Content(bench.models, Invented.book, waiting), Invented.book, bench.models) { _ in }
            }
            .padding(20)
        }
        try keep("5-read-41-chapters", width: 300, isPanel: true) { strip(Bench(Invented.sonnet), Invented.waiting) }
        try keep("5-read-what-changed", width: 300, isPanel: true) {
            let bench = Bench(Invented.sonnet)
            bench.models.choose(.apple, for: .names)
            return strip(bench, ReadingAmounts([.ties: ReadingAmount(chapters: 3, words: 7_120, questions: 3, tokens: 15_440)], chapters: 3))
        }
        for (name, width, scale) in [("5-read-something-new", 300.0, 1.0), ("5-read-something-new-largest-text", 260, 37.0 / 17)] {
            try keep(name, width: width, isPanel: true, scale: scale) {
                let bench = Bench(Invented.sonnet)
                bench.models.remember(Invented.book, Invented.anthropic.address, for: [.names, .ties])
                return strip(bench, ReadingAmounts([.facts: ReadingAmount(chapters: 3, words: 7_120, questions: 3, tokens: 15_440)], chapters: 3))
            }
        }
        for (name, problem) in [("no-credit", OnlineProblem.noCredit), ("wrong-key", .wrongKey), ("offline", .offline), ("model-gone", .modelGone), ("twice-as-much", .amountReached)] {
            try keep("5-\(name)", width: 300, isPanel: true) { strip(Bench(Invented.sonnet), Invented.waiting, problem) }
        }
        try keep("5-long-name-narrow", width: 240, isPanel: true) { strip(Bench(Self.long), nil, .modelGone, Self.long) }
        try keep("5-read-largest-text", width: 260, isPanel: true, scale: 37 / 17) { strip(Bench(Invented.sonnet), Invented.waiting) }
        try keep("5-no-credit-larger-text", width: 300, isPanel: true, scale: 26 / 17) { strip(Bench(Invented.sonnet), Invented.waiting, .noCredit) }
    }

    @Test func helpWithWording() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "pictures-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }
        func help(_ bench: Bench, _ text: String, _ language: LanguageTag = "en", _ selected: String? = nil) async throws -> WordingHelp {
            let folders = WorkFolders(root: root.appending(path: UUID().uuidString, directoryHint: .isDirectory), fileExtension: "project")
            try FileManager.default.createDirectory(at: folders.root, withIntermediateDirectories: true)
            var ids = IdentityMaker(InventedText.Dice(4))
            let session = ProjectSession(try OpenedProject.new(folders: folders, language: language, ids: &ids))
            try session.change("Start") { project, _ in
                let id = project.outline.all[0]
                try project.setSection(ProjectSection(header: project.sections[id]!.header, opening: [TextBlock(id: ids.make(), text: ExactString(text))]))
                return nil
            }
            let help = WordingHelp(bench.models, session) { [] }, range = selected.flatMap { Range((text as NSString).range(of: $0)) } ?? 0..<text.utf16.count
            help.ask(about: range, in: session.project.outline.all[0])
            try await wait { if case .asking = help.state { bench.models.hasApple == false } else { true } }
            return help
        }
        func apple(_ answer: String) -> Bench { Bench(apple: SharedModel(Answering(answer)), offersWording: true) }
        func keep(_ name: String, _ help: WordingHelp, width: CGFloat = 270, height: CGFloat = 520, scale: CGFloat = 1) throws {
            try self.keep(name, width: width, isPanel: true, scale: scale) { WordingPage(help: help) { _ in }.frame(height: height) }
        }
        let text = "Ysmay went down the stairs and then she went very slowly through the long dark hall to the door.", three = """
            wrong | “Went” is there twice, and “slowly” says what the long hall says already.
            version | Ysmay went down the stairs and crept through the long dark hall to the door.
            version | Ysmay went down the stairs and through the long dark hall to the door.
            version | Down the stairs she went, and then very slowly through the long dark hall to the door.
            """
        let chosen = try await help(apple(three), text)
        try keep("w-1-none-chosen", chosen)
        chosen.choose(1)
        try keep("w-2-chosen", chosen)
        try keep("w-3-below-a-narrow-page", chosen, width: 620, height: 230)
        try keep("w-4-least", chosen, width: 190)
        try keep("w-5-large", chosen, width: 330, height: 760, scale: 1.8)
        chosen.flip()
        try keep("w-6-as-it-was", chosen)
        try keep("w-7-nothing-wrong", try await help(apple("fine"), text))
        try keep("w-8-too-weak", try await help(apple("wrong | It is dull.\nversion | Oswin flew."), text))
        try keep("w-9-no-model", try await help(Bench(hasApple: false, offersWording: true), text))
        try keep("w-10-too-long", try await help(apple("fine"), String(repeating: text + " ", count: 9)))
        let arabic = try await help(apple("wrong | الجملة طويلة.\nversion | نزلت الدرج ببطء إلى الباب."), "نزلت الدرج ثم مشت ببطء شديد إلى الباب.", "ar")
        arabic.choose(0)
        try keep("w-11-right-to-left", arabic)
        try keep("w-12-one-word", try await help(apple("wrong | It is said often.\nversion | crept\nversion | walked"), text, "en", "slowly"))
    }

    private struct Answering: LanguageModel {
        let card = ModelCard(name: "plain", version: "1"), answer: String
        init(_ answer: String) { self.answer = answer }
        func problem(in language: LanguageTag?) -> ModelProblem? { nil }
        func answer(_ question: ModelQuestion) async throws -> String { answer }
    }
}
