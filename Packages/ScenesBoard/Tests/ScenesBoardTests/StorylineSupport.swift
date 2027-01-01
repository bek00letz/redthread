import AppKit
import BoardSurface
import InventedText
import PracticeBook
import ProjectModel
import ProjectSession
import StoryReading
import Testing
@testable import ScenesBoard

/// An invented book and its board of storylines, without a window.
@MainActor
final class StorylineStage {
    let session: ProjectSession, page: StorylinesController
    private let stage: Stage?, folder: URL?
    var opened: [ContentsItem.ID] = [], left = 0
    var board: BoardView { page.board }

    deinit { if let folder { try? FileManager.default.removeItem(at: folder) } }

    /// - Parameter reads: whether it is also read, which the board can do without.
    init(_ book: Project, size: CGSize = CGSize(width: 1180, height: 760), appearance: NSAppearance.Name = .aqua, textSize: CGFloat = 1, reads: Bool = false) async throws {
        if reads {
            let stage = try await Stage(book, [])
            (self.stage, session, folder) = (stage, stage.session, nil)
        } else {
            let (session, folder) = try Stage.open(book)
            (stage, self.session, self.folder) = (nil, session, folder)
        }
        page = StorylinesController(session, stage?.reader)
        page.onOpen = { [weak self] in self?.opened.append($0) }
        page.onLeave = { [weak self] in self?.left += 1 }
        page.view.appearance = NSAppearance(named: appearance)
        page.view.frame = CGRect(origin: .zero, size: size)
        page.view.layoutSubtreeIfNeeded()
        page.textSize *= textSize
        page.appear()
        await settle()
    }

    /// Until the words are counted.
    func settle() async { while let counting = page.counting { await counting.value } }

    /// As with the mouse: pressing picks, and letting go is the click.
    func click(_ id: BoardID, times: Int = 1) {
        if board.picked != [id] {
            board.picked = [id]
            page.board(board, didPick: [id])
        }
        page.board(board, didClick: id)
        if times == 2 { page.board(board, asksToOpen: id) }
    }

    func go(_ way: BoardWay) {
        guard case .to(let id) = page.board(board, goesFrom: board.picked.first, way) else { return }
        board.picked = [id]
        page.board(board, didPick: [id])
    }

    func press() { if let id = board.picked.first { page.board(board, asksToOpen: id) } }

    func name(_ id: BoardID) -> String? { board.contents.things.first { $0.id == id }?.spokenName }
    /// The scenes a storyline is in, by their titles.
    func scenes(_ line: String) -> [String] {
        page.book.lines.first { $0.name == line }?.stops.map { index in
            let stop = page.book.stops[index]
            return stop.title.isEmpty ? page.book.chapters[stop.chapter].title : stop.title
        } ?? []
    }
    func cell(_ line: String, _ stop: Int) throws -> BoardID { try #require(page.cell(line, stop)) }
    func line(_ name: String) throws -> BoardID { try #require(page.line(name)) }
    func rings() -> Int { board.contents.things.count { $0.spokenName.contains("not in ") } }
}

/// An invented mystery in which three storylines come out and one doesn't, and books of every other size.
enum StoryBooks {
    static func text(_ words: Int) -> String {
        let some = "the rain came in from the sea and nobody in the house said a word about it until the lamp went out again".split(separator: " ")
        let all = (0..<max(words, 0)).map { at in
            let word = String(some[at % some.count]), isFirst = at % some.count == 0, isLast = at % some.count == some.count - 1 || at == words - 1
            return (isFirst ? word.capitalizedFirst : word) + (isLast ? "." : "")
        }
        return stride(from: 0, to: all.count, by: some.count * 4).map { all[$0..<min($0 + some.count * 4, all.count)].joined(separator: " ") }.joined(separator: "\n\n")
    }

    static let chapters: [(title: String, words: Int, scenes: [String])] = [
        ("The lamp", 5200, ["Merrow is found", "Ilse counts the boats", "The boat is gone", "Greta asks questions"]),
        ("What the tide left", 4900, ["A letter under the chair", "The dock at night", "Tobin comes back"]),
        ("A coat on the hook", 5100, ["Merrow buys the boat", "Greta’s blue coat", "The envelope", "Supper for three"]),
        ("The auction", 2300, ["Going once", "The handwriting"]),
        ("The locked room", 2600, ["The key is warm", "What Tobin owes"]),
        ("Smoke on Sunday", 2400, ["Everybody runs", "The coat comes off"]),
        ("The dance", 1900, ["A slow song", "A bill of sale"]),
        ("Low water", 1200, ["Tobin pays"]),
        ("Two suitcases", 900, ["Ilse packs"]),
        ("The fire", 500, ["Who held the match"]),
        ("The lamp is lit", 120, ["Ilse stays"]),
    ]

    static let lines: [(name: String, color: String, on: [String], end: String?)] = [
        ("Who lit the fire?", "lavender", ["Merrow is found", "Greta asks questions", "The dock at night", "Greta’s blue coat", "The key is warm", "Everybody runs", "The coat comes off", "Ilse packs"], "Who held the match"),
        ("Will Ilse stay?", "sky", ["Ilse counts the boats", "Tobin comes back", "Supper for three", "What Tobin owes", "Everybody runs", "A slow song", "Ilse packs"], "Ilse stays"),
        ("Whose boat is it?", "butter", ["The boat is gone", "The dock at night", "Merrow buys the boat", "Going once", "The key is warm", "What Tobin owes"], "A bill of sale"),
        ("Who wrote the letter?", "pistachio", ["A letter under the chair", "The envelope", "The handwriting"], nil),
        ("Greta’s coat", "mint", ["Greta’s blue coat", "The key is warm"], "The coat comes off"),
        ("Tobin’s debt", "rose", ["Going once", "What Tobin owes", "Everybody runs", "A slow song"], "Tobin pays"),
    ]

    static func mystery(lines: Int = 6) throws -> Project {
        var book = try PracticeBook.book(chapters.map { chapter in
            (chapter.title, chapter.scenes.map { "= \($0)\n\n\($0 == "Merrow buys the boat" ? "Nine years earlier the boat was new. " : "")\(text(chapter.words / chapter.scenes.count))" })
        })
        var ids = IdentityMaker(InventedText.Dice(11))
        func scene(_ title: String) -> Subject? { book.sections.values.flatMap(\.scenes).first { $0.title.string == title }.map { .scene($0.id) } }
        for line in self.lines.prefix(lines) {
            let id = book.addLabel(name: ExactString(line.name), color: .palette(ExactString(line.color)), ids: &ids)
            for title in line.on { if let scene = scene(title) { try book.setStoryline(id, true, of: scene) } }
            if let end = line.end.flatMap(scene) { try book.setEnd(of: id, end) }
        }
        return book
    }

    static func hebrew() throws -> Project {
        var book = try PracticeBook.book([("המנורה", ["= הסירה\n\nהם ירדו אל המים. איש לא בא.", "= המכתב\n\nהיא קראה אותו פעמיים ושתקה."]), ("הגאות", ["= הבית הריק\n\nהדלת הייתה פתוחה כל הלילה."])], language: "he")
        var ids = IdentityMaker(InventedText.Dice(13))
        let line = book.addLabel(name: "של מי הסירה?", color: .palette("sky"), ids: &ids)
        for scene in book.outline.all.compactMap({ book.sections[$0]?.scenes.first?.id }) { try book.setStoryline(line, true, of: .scene(scene)) }
        return book
    }

    /// A screenplay is one script with many scenes, and a play has acts.
    static func script(_ role: SectionRole, _ title: String, _ scenes: Int, parts: Int = 1) throws -> Project {
        var ids = IdentityMaker(InventedText.Dice(14)), book = Project(id: ids.make(), title: "Trial", language: "en")
        for part in 0..<parts {
            let id = try book.addSection(role: role, title: ExactString(title), ids: &ids)
            try book.setSection(ProjectSection(header: book.sections[id]!.header, scenes: (0..<scenes).map { scene in
                ProjectScene(id: ids.make(), title: ExactString(parts == 1 ? "INT. FERRY, CABIN \(scene + 1) - NIGHT" : "Scene \(scene + 1)"), blocks: [TextBlock(id: ids.make(), text: ExactString(text(60 + (scene + part) * 53 % 300)))])
            }))
        }
        let all = book.outline.all.flatMap { book.sections[$0]?.scenes.map(\.id) ?? [] }
        let key = book.addLabel(name: "The key", color: .palette("rose"), ids: &ids), storm = book.addLabel(name: "Will the storm pass?", color: .palette("sky"), ids: &ids)
        for (index, scene) in all.enumerated() {
            if index % 3 == 0 { try book.setStoryline(key, true, of: .scene(scene)) }
            if index % 5 < 2 { try book.setStoryline(storm, true, of: .scene(scene)) }
        }
        try book.setEnd(of: storm, .scene(all[all.count - 2]))
        return book
    }

    /// - Parameter words: how long a scene is, by its number.
    static func long(_ chapters: Int, _ scenes: Int, lines: Int, words: (Int) -> Int = { 120 + $0 * 37 % 400 }) throws -> Project {
        var book = try PracticeBook.book((0..<chapters).map { chapter in
            ("The \(chapter + 1)th night", (0..<scenes).map { scene in
                (scenes > 1 ? "= Scene \(scene + 1) of the night\n\n" : "") + text(words(chapter * scenes + scene))
            })
        })
        var ids = IdentityMaker(InventedText.Dice(12))
        let all = book.outline.all.flatMap { id in book.sections[id]?.scenes.map(\.id) ?? [] }
        for line in 0..<lines {
            let id = book.addLabel(name: ExactString("Question number \(line + 1)"), color: .palette(ExactString(["sky", "rose", "mint", "butter", "lavender", "peach", "pistachio", "sand"][line % 8])), ids: &ids)
            for (index, scene) in all.enumerated() where index >= line * 3 && (index * 7 + line * 5) % (line % 5 * 3 + 7) == 0 { try book.setStoryline(id, true, of: .scene(scene)) }
            if line % 3 != 0, let last = all.last(where: { book.isIn(id, .scene($0)) }) { try book.setEnd(of: id, .scene(last)) }
        }
        return book
    }
}

extension String { fileprivate var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() } }
