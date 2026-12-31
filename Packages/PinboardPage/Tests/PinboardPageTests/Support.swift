import AppKit
import BoardSurface
import InventedText
import ProjectFile
import ProjectModel
import Testing
@testable import PinboardPage
@testable import ProjectSession

/// An open book with a pinboard, without a window. Everything in it is invented.
@MainActor
final class Table: PinboardGuide {
    let session: ProjectSession
    let desk: PinboardDesk
    let page: PinboardController
    let ilse: Subject, larkhouse: Subject, scene: Subject
    private let folder: URL

    /// Somebody the reading found and the book doesn't have yet.
    var found: (subject: Subject, name: ExactString)?
    var opened: [Subject] = []

    init(size: CGSize = CGSize(width: 960, height: 620), appearance: NSAppearance.Name = .aqua, isShown: Bool = true) throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "pinboard-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var fresh = IdentityMaker()
        session = ProjectSession(
            try OpenedProject.new(folders: WorkFolders(root: folder, fileExtension: "project"), language: "en", ids: &fresh), ids: IdentityMaker(InventedText.Dice(99))
        )
        var people: [Subject] = []
        try session.change("Sample") { project, ids in
            project = try InventedText.cast()
            people = [.item(project.addItem("Ilse Brandt", foundAs: .person, ids: &ids)), .item(project.addItem("Larkhouse", foundAs: .place, ids: &ids))]
            return nil
        }
        (ilse, larkhouse) = (people[0], people[1])
        let chapter = try #require(session.project.sections[session.project.outline.all[0]])
        scene = .scene(chapter.scenes[1].id)
        desk = PinboardDesk(session, clipboard: "test.fragment")
        page = PinboardController(desk)
        desk.guide = self
        page.view.appearance = NSAppearance(named: appearance)
        page.view.frame = CGRect(origin: .zero, size: size)
        page.view.layoutSubtreeIfNeeded()
        if isShown { page.appear() }
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    var pins: [Pin] { session.project.board?.pins ?? [] }
    var board: BoardView { page.board }
    var undos: [String] { session.history.past.dropFirst().map(\.name) }
    func thing(_ pin: PinID) throws -> BoardThing { try #require(board.contents.things.first { $0.id == page.name(pin) }) }

    /// The text view of the note that is being written.
    func paper() throws -> NSTextView {
        let scroll = try #require(page.writing?.paper.editor.view as? NSScrollView)
        return try #require(scroll.documentView as? NSTextView)
    }

    func clipboard(_ fill: (NSPasteboard) -> Void) -> NSPasteboard {
        let board = NSPasteboard(name: .init("pinboard-\(UUID().uuidString)"))
        board.clearContents()
        fill(board)
        return board
    }

    // MARK: The guide

    var choices: [SubjectChoice] {
        let contents = Contents(session.project)
        return ([scene, ilse, larkhouse]).compactMap { one in SubjectLook(one, in: session.project, contents).map { SubjectChoice(one, $0) } }
    }

    func confirm(_ subject: Subject) throws {
        guard let found, found.subject == subject, session.project.item(ItemID(subject.uuid)) == nil else { return }
        try session.change("Add person") { project, _ in
            try project.addItem(found.name, id: ItemID(subject.uuid), foundAs: .person)
            return nil
        }
    }

    func open(_ subject: Subject) { opened.append(subject) }
    func firstName(of subject: Subject) -> String? { subject == ilse ? "Ilse" : nil }
}
