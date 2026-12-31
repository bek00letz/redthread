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
import Testing
@testable import PeopleBoard

/// Names whoever is on a list, and nobody else.
struct Listed: NameSuggester {
    let fingerprint = "listed"
    let names: [String]
    func suggest(_ request: SuggestionRequest) async throws -> Suggestion { Suggestion(names: names.filter(request.passage.contains).map { .init($0, .person) }) }
}

/// Says the same ties wherever it finds their words.
struct ToldTies: TieSuggester {
    var fingerprint = "told", room = 100_000
    let ties: [SaidTie]
    func ties(in question: TieQuestion) async throws -> [SaidTie] { ties.filter { question.passage.contains($0.quote) } }
}

private struct Quiet: ReadingConditions { var waiting: Waiting? { nil } }

struct TookTooLong: Error {}

/// An invented book that is read, and its board of people without a window.
@MainActor
final class Stage {
    let session: ProjectSession, reader: BookReader
    private(set) var desk: PeopleDesk
    private(set) var page: PeopleBoardController
    var opened: [ItemID] = [], went: [Passage] = []
    private let folder: URL

    /// - Parameters:
    ///   - chapters: one text each.
    ///   - sample: a whole book instead of them.
    init(
        _ chapters: [String], _ names: [String], ties: [SaidTie] = [], hasModel: Bool = true, book sample: Project? = nil, size: CGSize = CGSize(width: 960, height: 640), appearance: NSAppearance.Name = .aqua
    ) async throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "people-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var fresh = IdentityMaker()
        session = ProjectSession(
            try OpenedProject.new(folders: WorkFolders(root: folder, fileExtension: "project"), language: "en", ids: &fresh), ids: IdentityMaker(InventedText.Dice(7))
        )
        try session.change("Sample") { project, ids in
            var book = Project(id: project.id, title: "Trial")
            for text in chapters {
                let id = try book.addSection(role: .chapter, ids: &ids)
                try book.type(text, replacing: 0..<0, in: id, ids: &ids)
            }
            project = sample ?? book
            return nil
        }
        var pace = ReadingPace()
        pace.pause = .milliseconds(20)
        pace.betweenResults = .milliseconds(50)
        pace.betweenSaves = .milliseconds(20)
        let model = ReadingModel(names: Listed(names: names), phrases: PracticeSorter(PracticeSuggester()), ties: ties.isEmpty ? nil : ToldTies(ties: ties))
        reader = BookReader(session, model: hasModel ? model : nil, conditions: Quiet(), pace: pace)
        desk = PeopleDesk(session, reader)
        page = PeopleBoardController(desk)
        try await settle()
        set(size, appearance)
        page.appear()
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    private func set(_ size: CGSize, _ appearance: NSAppearance.Name) {
        desk.chapter = { [session] id in "Chapter \((session.project.outline.all.firstIndex(of: id) ?? 0) + 1)" }
        page.onOpenCard = { [weak self] in self?.opened.append($0) }
        page.onGo = { [weak self] words, _ in self?.went.append(words) }
        page.view.appearance = NSAppearance(named: appearance)
        page.view.frame = CGRect(origin: .zero, size: size)
        page.view.layoutSubtreeIfNeeded()
    }

    /// Closes the board and opens it as after a launch.
    func openAgain(_ appearance: NSAppearance.Name = .aqua) {
        page.disappear()
        let size = page.view.frame.size
        desk = PeopleDesk(session, reader)
        page = PeopleBoardController(desk)
        set(size, appearance)
        page.appear()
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
    func id(_ name: String) throws -> ItemID { try #require(reader.reading?.record.entities.first { $0.label == name }, "\(name)").id }
    func name(_ name: String, _ relative: String? = nil) throws -> BoardID { PeopleLines.id(OnBoard(try id(name), relative)) }
    func thing(_ name: String, _ relative: String? = nil) throws -> BoardThing {
        let id = try self.name(name, relative)
        return try #require(board.contents.things.first { $0.id == id }, "\(name)")
    }

    func card(_ name: String) throws -> BoardCard {
        guard case .card(let card) = try thing(name).face else { throw TookTooLong() }
        return card
    }

    /// Where everybody stands, by name.
    var places: [BoardID: CGPoint] { Dictionary(uniqueKeysWithValues: board.contents.things.map { ($0.id, $0.frame.origin) }) }

    /// What the author says two of them are.
    func say(_ one: String, _ relation: Relation, _ two: String, word: String? = nil) throws {
        let world = try #require(reader.reading?.record.entities.first).world
        try reader.keep(FamilyAnswer(Tie(try id(one), try id(two), relation, in: world, word: word, basis: .author), called: [one, two], isTrue: true))
    }

    func type(_ text: String, in chapter: Int = 0) throws {
        try session.change("Typing") { project, ids in
            let id = project.outline.all[chapter]
            try project.type(text, replacing: 0..<0, in: id, ids: &ids)
            return nil
        }
    }

    func rename(_ old: String, _ new: String) throws {
        let changes = changes(old, new)
        try session.change("Rename") { project, _ in
            try project.rename(changes)
            return nil
        }
    }

    /// As the app does it, which tells the reading before.
    func renameEverywhere(_ old: String, _ new: String) throws {
        try reader.expect(#require(NewNames(id(old), [(old, new)], changes(old, new))))
        try rename(old, new)
    }

    private func changes(_ old: String, _ new: String) -> [Project.NameChange] {
        session.project.texts.compactMap { text in
            let all = text.text.string, parts = all.ranges(of: old).map { range in
                Project.NameChange.Part(range.lowerBound.utf16Offset(in: all)..<range.upperBound.utf16Offset(in: all), ExactString(new))
            }
            return parts.isEmpty ? nil : .init(text.place, was: text.text, parts: parts)
        }
    }
}

/// Invented people and families of any number.
enum Crowd {
    static let first = ["Ada", "Bruno", "Celia", "Dorin", "Edda", "Falk", "Greta", "Henrik", "Ilse", "Jonas", "Kaia", "Lorenz", "Mira", "Nils", "Olga", "Perrin", "Quinta", "Rasmus", "Sella", "Tobin"]
    static let last = ["Arden", "Brandt", "Corvin", "Dahl", "Ebner", "Fenn", "Garrow", "Hale", "Iversen", "Jorn", "Kell", "Lund", "Moller", "Nord", "Orley"]
    static func names(_ count: Int) -> [String] { (0..<count).map { "\(first[$0 % first.count]) \(last[($0 / first.count + $0 % first.count) % last.count])" } }
}
