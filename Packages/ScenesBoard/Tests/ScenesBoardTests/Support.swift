import AppKit
import BoardSurface
import InventedText
import PracticeBook
import ProjectFile
import ProjectModel
import ProjectSession
import StoryFacts
import StoryMemory
import StoryReading
import StoryTime
import Testing
@testable import ScenesBoard

/// Names whoever is on a list, and nobody else.
struct Listed: NameSuggester {
    let fingerprint = "listed"
    let names: [String]
    func suggest(_ request: SuggestionRequest) async throws -> Suggestion { Suggestion(names: names.filter(request.passage.contains).map { .init($0, .person) }) }
}

private struct Quiet: ReadingConditions { var waiting: Waiting? { nil } }
struct TookTooLong: Error {}

/// An invented book that is read, and its board of scenes without a window.
@MainActor
final class Stage {
    let session: ProjectSession, reader: BookReader, page: ScenesBoardController
    var opened: [ItemID] = [], went: [Passage] = [], left = 0
    private let folder: URL

    init(_ book: Project, _ names: [String], size: CGSize = CGSize(width: 1180, height: 620), appearance: NSAppearance.Name = .aqua) async throws {
        (session, folder) = try Self.open(book)
        var pace = ReadingPace()
        (pace.pause, pace.betweenResults, pace.betweenSaves) = (.milliseconds(20), .milliseconds(50), .milliseconds(20))
        reader = BookReader(session, model: ReadingModel(names: Listed(names: names), phrases: PracticeSorter(PracticeSuggester())), conditions: Quiet(), pace: pace)
        page = ScenesBoardController(session, reader)
        page.chapter = { [session] in session.project.sectionNumbers[$0].map { "Chapter \($0)" } ?? "Untitled" }
        page.onOpenCard = { [weak self] in self?.opened.append($0) }
        page.onGo = { [weak self] words, _ in self?.went.append(words) }
        page.onLeave = { [weak self] in self?.left += 1 }
        try await settle()
        page.view.appearance = NSAppearance(named: appearance)
        page.view.frame = CGRect(origin: .zero, size: size)
        page.view.layoutSubtreeIfNeeded()
        page.appear()
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    /// A book that nobody reads yet, and where its files are.
    static func open(_ book: Project) throws -> (ProjectSession, URL) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "scenes-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var fresh = IdentityMaker()
        let session = ProjectSession(try OpenedProject.new(folders: WorkFolders(root: folder, fileExtension: "project"), language: "en", ids: &fresh), ids: IdentityMaker(InventedText.Dice(7)))
        try session.change("Sample") { project, _ in
            project = book
            return nil
        }
        return (session, folder)
    }

    /// Until everything is read, counted in looks, because on a busy Mac seconds pass without one.
    func settle() async throws {
        for _ in 0..<12_000 {
            if reader.isAtRest, reader.isCurrent { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        throw TookTooLong()
    }

    var board: BoardView { page.board }
    func item(_ name: String) throws -> ItemID { try #require(reader.reading?.record.entities.first { $0.label == name }, "\(name)").id }
    func card(_ name: String) throws -> BoardID { BoardID(try item(name).uuid) }
    func face(_ name: String) throws -> BoardCard {
        let id = try card(name)
        guard case .card(let card) = board.contents.things.first(where: { $0.id == id })?.face else { throw TookTooLong() }
        return card
    }
    func stop(_ index: Int) -> BoardID { page.cast.stops[index].id }
    func row(_ name: String) throws -> Int {
        let id = try item(name)
        return try #require(page.cast.rows.firstIndex { $0.who == .item(id) }, "\(name)")
    }
    func pick(_ id: BoardID) {
        board.picked = [id]
        page.board(board, didPick: [id])
    }
    var dashed: [BoardThread] { board.contents.threads.filter(\.style.isDashed) }
}

/// Invented books of any length.
enum Books {
    static let names = ["Isolde", "Maren", "Tobin", "Perrin", "Edda", "Quill"]
    static func told(_ who: [String]) -> String { who.isEmpty ? "It rained." : who.map { "Then \($0) came in, and \($0) sat down." }.joined(separator: " ") }

    static func short() throws -> Project {
        func scene(_ title: String, _ who: [String], before: String = "") -> String { "= \(title)\n\n\(before)\(told(who))" }
        return try PracticeBook.book([
            ("The lamp", [scene("The lamp goes out", ["Isolde", "Maren"]), scene("Salt on the stairs", ["Isolde", "Tobin"]), scene("A visitor", ["Isolde", "Perrin"])]),
            ("Salt", [scene("The old boat", ["Maren", "Tobin"], before: "Nine years earlier the boat was new. "), scene("The ledger", ["Isolde", "Perrin", "Maren"]), scene("Fog", ["Isolde"])]),
            ("The far shore", [scene("Low water", ["Isolde", "Perrin"]), scene("Nobody at home", []), scene("The letter", ["Isolde", "Maren", "Edda"]), scene("Going back", ["Isolde", "Perrin"])]),
        ], loose: [scene("The dance", ["Isolde", "Tobin"])])
    }

    /// Somebody is in every scene, somebody in every second, and so on, and one of them is away in the middle.
    static func long(_ chapters: Int, _ scenes: Int) throws -> Project {
        let count = chapters * scenes
        return try PracticeBook.book((0..<chapters).map { chapter in
            ("", (0..<scenes).map { scene in
                let at = chapter * scenes + scene
                return told(names.enumerated().filter { index, _ in index == 1 ? at < count / 4 || at > count * 3 / 4 : (at / max(scenes / 2, 1) + index) % (index + 1) == 0 }.map(\.element))
            })
        })
    }
}
