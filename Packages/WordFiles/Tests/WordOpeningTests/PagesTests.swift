import Foundation
import ProjectSession
import Synchronization
import Testing
@testable import WordFiles
@testable import WordOpening

/// Pages, as far as opening a document goes. Nothing on the Mac is started or asked.
private final class PretendPages: PagesApp {
    struct State {
        var isInstalled = true, isRunning = false
        var permission = Permission.given
        /// What it has open, by place. The author's own are in here too.
        var open: Set<URL> = []
        var word = Data()
        var words = OriginalWords()
        var openFails: PagesFailure?
        var exportFails: PagesFailure?
        /// Only writes where there already is a file, as an app in a sandbox may.
        var needsFile = false
        var holdsOnOpening = false
        var log: [String] = []
        var name = ""
    }
    enum Permission { case given, yes, no, refusedBefore }

    let state: Mutex<State>
    init(_ change: (inout State) -> Void = { _ in }) {
        var state = State()
        change(&state)
        self.state = Mutex(state)
    }

    var now: State { state.withLock { State(isInstalled: $0.isInstalled, isRunning: $0.isRunning, open: $0.open, log: $0.log, name: $0.name) } }
    private func note(_ line: String) { state.withLock { $0.log.append(line) } }

    func find() async -> URL? { state.withLock { $0.isInstalled } ? URL(filePath: "/Applications/Pages.app") : nil }
    func start(_ app: URL) async throws -> Bool {
        state.withLock { state in
            defer { state.isRunning = true }
            if !state.isRunning { state.log.append("start") }
            return !state.isRunning
        }
    }
    func needsPermission() async throws -> Bool {
        let permission = state.withLock { $0.permission }
        if permission == .refusedBefore { throw PagesFailure.notAllowed }
        return permission != .given
    }
    func askPermission() async throws {
        note("permission")
        if state.withLock({ $0.permission }) == .no { throw PagesFailure.notAllowed }
    }
    func open(_ file: URL) async throws {
        #expect(FileManager.default.fileExists(atPath: file.path))
        state.withLock { $0.log.append("open"); $0.name = file.lastPathComponent }
        while state.withLock({ $0.holdsOnOpening }) { try? await Task.sleep(for: .milliseconds(5)) }
        if let failure = state.withLock({ $0.openFails }) { throw failure }
        _ = state.withLock { $0.open.insert(file) }
    }
    func words(of file: URL) async -> OriginalWords { state.withLock { $0.words } }
    func export(_ file: URL, to target: URL) async throws {
        note("export")
        let state = state.withLock { State(word: $0.word, exportFails: $0.exportFails, needsFile: $0.needsFile) }
        if let failure = state.exportFails { throw failure }
        if state.needsFile, !FileManager.default.fileExists(atPath: target.path) { throw PagesFailure.notExported }
        try state.word.write(to: target)
    }
    func close(_ file: URL) async { state.withLock { if $0.open.remove(file) != nil { $0.log.append("close") } } }
    @MainActor func show() {}
    func quitIfUnused() async {
        state.withLock { state in
            guard state.open.isEmpty else { return }
            state.isRunning = false
            state.log.append("quit")
        }
    }
}

@Suite("Opening a Pages document")
struct PagesTests {
    /// Everything for one test, in a folder of its own.
    private final class Table {
        let place = FileManager.default.temporaryDirectory.appending(path: "pages-\(UUID().uuidString)", directoryHint: .isDirectory)
        var ours: URL { place.appending(path: "ours") }
        let document: URL

        init(_ name: String = "The Late Boat.pages", folder: [String]? = nil) throws {
            document = place.appending(path: name)
            try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
            if let folder {
                try FileManager.default.createDirectory(at: document, withIntermediateDirectories: true)
                for name in folder { try Data("x".utf8).write(to: document.appending(path: name)) }
            } else {
                try Self.zip(["Index/Document.iwa"]).write(to: document)
            }
        }

        deinit { try? FileManager.default.removeItem(at: place) }

        static func zip(_ names: [String]) throws -> Data {
            var zip = ZipWriter()
            for name in names { try zip.add(name, Data("x".utf8)) }
            return zip.finished()
        }

        var left: [String] { (try? FileManager.default.contentsOfDirectory(atPath: ours.path)) ?? [] }
    }

    private func pages(_ body: String = p("The boat was late."), _ change: (inout PretendPages.State) -> Void = { _ in }) throws -> PretendPages {
        let word = try HandMadeFile(body).data()
        return PretendPages { $0.word = word; change(&$0) }
    }

    private func desk(_ pages: PretendPages, _ table: Table, _ fetching: Fetching = Fetching()) -> PagesDesk {
        PagesDesk(pages, folder: table.ours, app: "App", fetching: fetching)
    }

    private func failure(_ desk: PagesDesk, _ file: URL) async -> PagesFailure? {
        do { _ = try await desk.copy(of: file) } catch { return error as? PagesFailure }
        return nil
    }

    @Test("A copy is opened and closed, the document stays as it is, and nothing is left", arguments: [nil, ["Index.zip", "preview.jpg"]])
    func all(folder: [String]?) async throws {
        let table = try Table(folder: folder), pages = try pages(), desk = desk(pages, table)
        let before = try FileManager.default.subpathsOfDirectory(atPath: table.place.path).filter { !$0.hasPrefix("ours") }
        let copy = try await desk.copy(of: table.document)
        await desk.untilTidy()
        let book = try ReadFile(copy, name: "The Late Boat").book()
        #expect(book.source == .pages && book.project.allWords.contains("The boat was late."))
        #expect(pages.now.log == ["start", "open", "export", "close", "quit"] && !pages.now.isRunning)
        #expect(pages.now.name == "The Late Boat (for App 1).pages")
        #expect(table.left.isEmpty)
        #expect(try FileManager.default.subpathsOfDirectory(atPath: table.place.path).filter { !$0.hasPrefix("ours") } == before)
    }

    @Test("Pages that was running goes on, with the author's documents in it, also this very one")
    func running() async throws {
        let table = try Table(), pages = try pages { $0.isRunning = true; $0.open = [table.document] }, desk = desk(pages, table)
        _ = try await desk.copy(of: table.document)
        await desk.untilTidy()
        #expect(pages.now.log == ["open", "export", "close"] && pages.now.isRunning && pages.now.open == [table.document])
    }

    @Test("Where Pages may not make a file, there is one for it to replace")
    func refused() async throws {
        let table = try Table(), pages = try pages { $0.needsFile = true }, desk = desk(pages, table)
        #expect(try await !desk.copy(of: table.document).word.isEmpty)
        await desk.untilTidy()
        #expect(pages.now.log == ["start", "open", "export", "export", "close", "quit"])
    }

    @Test("macOS asks once, and that is said while it does")
    func permission() async throws {
        let table = try Table(), stages = Mutex<[PagesDesk.Stage]>([])
        for (permission, expected) in [(PretendPages.Permission.yes, [PagesDesk.Stage.working, .asking, .working]), (.given, [.working])] {
            stages.withLock { $0 = [] }
            _ = try await desk(pages { $0.permission = permission }, table).copy(of: table.document) { stage in stages.withLock { $0.append(stage) } }
            #expect(stages.withLock { $0 } == expected)
        }
        for permission in [PretendPages.Permission.no, .refusedBefore] {
            let pages = try pages { $0.permission = permission }, desk = desk(pages, table)
            #expect(await failure(desk, table.document) == .notAllowed)
            await desk.untilTidy()
            #expect(!pages.now.log.contains("open") && pages.now.log.last == "quit" && table.left.isEmpty)
        }
    }

    @Test("What Pages can't do is passed on, and tidied up after")
    func failures() async throws {
        let table = try Table()
        for reason in [PagesFailure.notOpened, .noAnswer, .closed] {
            let pages = try pages { $0.openFails = reason }, desk = desk(pages, table)
            #expect(await failure(desk, table.document) == reason)
            await desk.untilTidy()
            #expect(table.left.isEmpty)
        }
        let pages = try pages { $0.exportFails = .notExported }, desk = desk(pages, table)
        #expect(await failure(desk, table.document) == .notExported)
        await desk.untilTidy()
        #expect(pages.now.open.isEmpty && !pages.now.isRunning)
        #expect(await failure(self.desk(try self.pages { $0.word = Data() }, table), table.document) == .notExported)
    }

    @Test("Without Pages, or with a password, nothing is started")
    func early() async throws {
        let table = try Table(), none = try pages { $0.isInstalled = false }
        #expect(await failure(desk(none, table), table.document) == .notInstalled)
        #expect(none.now.log.isEmpty && table.left.isEmpty)
        #expect(await failure(desk(try pages(), table), table.place.appending(path: "Gone.pages")) == .unreadable)

        let folder = try Table(folder: ["Index.zip", ".iwpv2", ".iwph"]), file = try Table()
        try Table.zip(["Index.zip", ".iwpv2"]).write(to: file.document)
        for table in [folder, file] {
            let pages = try pages(), desk = desk(pages, table)
            #expect(await failure(desk, table.document) == .locked)
            await desk.untilTidy()
            #expect(pages.now.log.isEmpty && table.left.isEmpty)
        }
    }

    @Test("Someone who stops waiting leaves nothing open, and the next document can come at once")
    func cancelled() async throws {
        let table = try Table(), pages = try pages { $0.holdsOnOpening = true }, desk = desk(pages, table), document = table.document
        let first = Task { try await desk.copy(of: document) }
        while !pages.now.log.contains("open") { try await Task.sleep(for: .milliseconds(5)) }
        first.cancel()
        let second = Task { try await desk.copy(of: document) }
        while pages.now.log.filter({ $0 == "open" }).count < 2 { try await Task.sleep(for: .milliseconds(5)) }
        pages.state.withLock { $0.holdsOnOpening = false }
        await #expect(throws: CancellationError.self) { try await first.value }
        #expect(try await !second.value.word.isEmpty)
        await desk.untilTidy()
        let log = pages.now.log
        #expect(log.filter { $0 == "start" }.count == 1 && log.filter { $0 == "quit" }.count == 1 && log.last == "quit")
        #expect(pages.now.open.isEmpty && table.left.isEmpty)
    }

    @Test("One in iCloud is brought first, and one that can't be says so")
    func cloud() async throws {
        let table = try Table(), looks = Mutex(0), stages = Mutex<[PagesDesk.Stage]>([])
        var fetching = Fetching(pause: .milliseconds(1))
        fetching.cloud = .init(state: { _ in looks.withLock { $0 += 1; return $0 < 4 ? .elsewhere : .here } }, bring: { _ in })
        _ = try await desk(pages(), table, fetching).copy(of: table.document) { stage in stages.withLock { $0.append(stage) } }
        #expect(stages.withLock { $0 } == [.fetching, .working])
        // What was wrong the last time doesn't count.
        looks.withLock { $0 = 0 }
        fetching.cloud = .init(state: { _ in looks.withLock { $0 += 1; return $0 < 4 ? .stuck : .here } }, bring: { _ in })
        #expect(await failure(desk(try pages(), table, fetching), table.document) == nil)
        fetching.cloud = .init(state: { _ in .stuck }, bring: { _ in })
        #expect(await failure(desk(try pages(), table, fetching), table.document) == .inCloud)
        fetching.cloud = .init(state: { _ in .elsewhere }, bring: { _ in throw CocoaError(.ubiquitousFileUnavailable) })
        #expect(await failure(desk(try pages(), table, fetching), table.document) == .inCloud)
    }

    @Test("A document that is locked in the Finder leaves no copy that can't be deleted")
    func locked() async throws {
        let table = try Table(), files = FileManager.default
        try files.setAttributes([.immutable: true], ofItemAtPath: table.document.path)
        defer { try? files.setAttributes([.immutable: false], ofItemAtPath: table.document.path) }
        let desk = desk(try pages(), table)
        #expect(await failure(desk, table.document) == nil)
        await desk.untilTidy()
        #expect(table.left.isEmpty)
        #expect(try files.attributesOfItem(atPath: table.document.path)[.immutable] as? Bool == true)
    }

    @Test("A name of any length makes a name the disk takes")
    func names() {
        let long = String(repeating: "Лодка", count: 40)
        let name = PagesDesk.name(for: URL(filePath: "/x/\(long).pages"), app: "App", 12)
        #expect(name.utf8.count < 255 && name.hasPrefix("Лодка") && name.hasSuffix(" (for App 12).pages"))
    }

    // MARK: What Pages left out

    private func report(_ body: String, _ original: OriginalWords) throws -> WordReport {
        try ReadFile(.init(word: HandMadeFile(body).data(), original: original), name: "Boat").book().report
    }

    @Test("Words that are in the document and not in the copy are in the report, with their place")
    func missing() throws {
        let body = p("The boat was late.") + p("Nobody minded.") + p("“Good,” said Orla.")
        let all = "The boat was late.\nNobody minded.\n\"Good,\" said Orla."
        #expect(try !report(body, .init(text: all)).hasLosses)
        // Silence is no answer, and is said.
        let silent = try report(body, .init())
        #expect(!silent.hasLosses && silent.count(.notCompared) == 1)
        #expect(try report(body, .init(text: all)).count(.notCompared) == 0)

        let lost = try report(body, .init(text: "The boat was late.\nA lamp went out.\nNobody minded.\n\"Good,\" said Orla.", boxes: ["Tide table\nfor March"], moviesAndSounds: 2))
        let line = try #require(lost[.leftOutBefore])
        #expect(line.count == 2 && line.items.map(\.text) == ["Tide table\nfor March", "A lamp went out."])
        #expect(line.items.last?.place?.near == "The boat was late.")
        #expect(lost.count(.moviesAndSounds) == 2 && lost.lossCount == 4)
        #expect(lost.plainText.contains("A lamp went out."))
    }

    @Test("The same line twice is missed when one of them is gone")
    func twice() throws {
        #expect(try report(p("Again."), .init(text: "Again.\nAgain.")).count(.leftOutBefore) == 1)
    }

    @Test("What only looks different is not missing")
    func different() throws {
        // Divided elsewhere, a box that came along and is in the report already, and the number of a note among the words.
        let body = p("The boat") + p("was late.") + "<w:tbl><w:tr><w:tc>\(p("Tide table"))</w:tc></w:tr></w:tbl>" + p("Nobody minded it.")
        let lost = try report(body, .init(text: "The boat was late.\nNobody minded1 it.\n\u{FFFC}\n", boxes: ["Tide table"]))
        #expect(lost.count(.leftOutBefore) == 0 && lost.count(.tables) == 1)
    }

    // MARK: Words

    @Test("Nothing about a Pages document speaks of a Word file, unless it is about the copy")
    @MainActor func words() throws {
        let desk = Desk(), book = try ReadFile(.init(word: HandMadeFile(Books.small).data(), original: .init()), name: "Boat").book()
        _ = try book.keep(in: desk.folders)
        #expect(Arrival.of(book.project.id, in: desk.folders)?.source == .pages)
        for words in [BookSource.pages.openingTitle, BookSource.pages.nothingLost, BookSource.pages.reportNote, BookSource.pages.notMade(isDiskFull: true), BookSource.pages.notMade(isDiskFull: false)] {
            #expect(words.contains("Pages") && !words.contains("Word"))
        }
        #expect(BookSource(URL(filePath: "/x/Boat.PAGES")) == .pages && BookSource(URL(filePath: "/x/Boat.docx")) == .word)
    }

    @Test("Every failure says what to do next, and never to open the copy in Word", arguments: [
        PagesFailure.notInstalled, .notStarted, .notAllowed, .locked, .inCloud, .diskFull, .unreadable, .notOpened, .notExported, .badCopy, .tooLarge, .noAnswer, .closed,
    ])
    func advice(_ failure: PagesFailure) {
        let words = failure.words(for: "The Late Boat", app: "App")
        #expect(words.title == "“The Late Boat” can’t be opened" && words.advice.hasSuffix(".") && !words.advice.contains("!"))
        #expect(!words.advice.contains("in Word") && (failure.way == .automationSettings) == words.advice.contains("System Settings"))
    }

    @Test("A copy that can't be read is told as what it is")
    func badCopy() throws {
        #expect(throws: PagesFailure.badCopy) { try ReadFile(.init(word: Data("nonsense".utf8), original: .init()), name: "Boat") }
        #expect(PagesFailure(CocoaError(.fileWriteOutOfSpace)) == .diskFull && PagesFailure(CocoaError(.fileReadCorruptFile)) == .unreadable)
    }

    @Test("A report from before there were two kinds is one of a Word file")
    @MainActor func older() throws {
        let desk = Desk(), book = try Books.read(Books.small).book()
        _ = try book.keep(in: desk.folders)
        let file = desk.folders.arrival(book.project.id).appending(path: "report.json")
        var label = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        #expect(label.removeValue(forKey: "source") as? String == "word")
        try JSONSerialization.data(withJSONObject: label).write(to: file)
        #expect(Arrival.of(book.project.id, in: desk.folders)?.source == .word)
    }
}
