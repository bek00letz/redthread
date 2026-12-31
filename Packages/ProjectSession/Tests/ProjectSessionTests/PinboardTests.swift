import Foundation
import InventedText
@testable import ProjectFile
import ProjectModel
import Testing
@testable import ProjectSession

/// The pinboard of an open book. `BookLifeTests` pins at random, through kills and another Mac.
@Suite("Pinboard") @MainActor
struct PinboardTests {
    let desk: Desk
    init() throws { desk = try Desk() }

    private func open() throws -> (session: ProjectSession, url: URL) {
        let url = try desk.save(InventedText.novel(), as: "Novel")
        return (try desk.open(url), url)
    }

    private let origin = PinPlace(x: 0, y: 0)

    @Test("Each thing done on the board is one undo, counts as no writing, and says what it was")
    func undo() throws {
        let (session, _) = try open(), before = session.project, chapter = session.firstChapter
        let one = try #require(try session.addPin(.note("One"), at: origin)), two = try #require(try session.addPin(.note("Two"), at: PinPlace(x: 300, y: 0)))
        try session.movePins([one: PinPlace(x: 10, y: 10), two: PinPlace(x: 310, y: 10)])
        try session.updatePin(one) { $0.shows = .note("One, longer") }
        try session.tiePins(one, two)
        try session.givePin(one, to: .section(chapter))
        try session.takePin(one, from: .section(chapter))
        try session.bringPinsToFront([one])
        try session.takeOffBoard([one, two])
        #expect(session.project.board?.isEmpty == true && session.package.writing.isEmpty)
        #expect(session.history.past.map(\.name) == ["Pin", "Pin", "Move pins", "Change pin", "Tie thread", "Belongs to", "No longer belongs to", "Bring to front", "Remove pins"])
        while session.undo() {}
        #expect(session.project.board?.isEmpty == true && session.project.sections == before.sections)
        while session.redo() {}
        #expect(throws: EditError.noSuchPin) { try session.movePins([one: origin]) }
        #expect(session.history.past.count == 9)
    }

    @Test("Whoever a new note belongs to comes into the book with its first letter, and the rest of the word is the same undo")
    func writingForSomebodyNew() throws {
        let (session, _) = try open(), id = ItemID(UUID())
        var pin: PinID?
        for length in 1...7 {
            pin = try session.writePin(pin, String("The oil".prefix(length)), newAt: origin, belongingTo: [.item(id)], typed: (length - 1, length)) {
                try session.change("Add person") { project, _ in
                    try project.addItem("Marek", id: id, foundAs: .person)
                    return nil
                }
            }
        }
        let note = try #require(session.project.board?.pins.first)
        #expect(session.project.belongings.owners(of: note) == [.item(id)] && note.shows == .note("The oil") && session.history.past.map(\.name) == ["Note"])
        session.undo()
        #expect(session.project.item(id) == nil && session.project.board?.pins == [])
        session.redo()
        #expect(session.project.item(id) != nil && session.project.board?.pin(note.id)?.shows == .note("The oil"))
        // If somebody can't come into the book, there is no note either.
        #expect(throws: EditError.self) { try session.writePin(nil, "A", newAt: origin) { throw EditError.noSuchItem } }
        #expect(session.project.board?.pins.count == 1)
    }

    @Test("What was asked last is at the end, once, and only the last ones are kept")
    func asked() {
        var memory = WindowMemory()
        for number in 0..<250 { memory.wasAsked("\(number)") }
        memory.wasAsked("100")
        #expect(memory.asked.count == 200 && memory.asked.last == "100" && memory.asked.filter { $0 == "100" }.count == 1 && memory.asked.first == "50")
    }

    @Test("A new note is pinned with its first letter, and what is written in one go is one undo")
    func writing() throws {
        let (session, _) = try open(), chapter = Subject.section(session.firstChapter), place = PinPlace(x: 40, y: 60)
        #expect(try session.writePin(nil, "", newAt: place) == nil && session.history.past.isEmpty)
        var pin: PinID?
        for length in 1...7 {
            pin = try session.writePin(pin, String("The oil".prefix(length)), newAt: place, belongingTo: [chapter], typed: (length - 1, length))
        }
        let note = try #require(session.project.board?.pins.first)
        #expect(session.project.board?.pins.count == 1 && note.shows == .note("The oil") && note.at == place)
        #expect(session.project.belongings.owners(of: note) == [chapter] && session.package.writing.isEmpty)
        #expect(session.history.past.map(\.name) == ["Note"])
        session.endRun()
        try session.writePin(note.id, "The oil.", typed: (7, 8))
        #expect(session.history.past.count == 2)
        session.undo()
        #expect(session.project.board?.pin(note.id)?.shows == .note("The oil"))
        session.undo()
        #expect(session.project.board?.pins == [])
    }

    @Test("A thread gets a few words and loses them, each one undo")
    func words() throws {
        let (session, _) = try open()
        let one = try #require(try session.addPin(.note("One"), at: origin)), two = try #require(try session.addPin(.note("Two"), at: origin))
        let thread = try #require(try session.tiePins(one, two))
        try session.labelThread(thread, "paid for it")
        #expect(session.project.board?.threads.first?.label == "paid for it")
        try session.labelThread(thread, "")
        session.undo()
        #expect(session.project.board?.threads.first?.label == "paid for it")
    }

    @Test("A PDF comes along with its pin, is there after a crash, and is in the file after a save")
    func pdf() async throws {
        let (session, url) = try open(), data = Data("%PDF-1.7 invented".utf8)
        let name = try #require(AssetName(data: data, fileExtension: "pdf"))
        try session.addPin(.pdf(name, page: 2, name: "Tide tables"), at: origin, bringing: [name: data])
        await session.flush()
        let pinned = session.project
        await desk.crash(session)
        let again = try desk.open(url)
        #expect(again.project == pinned && again.undoName == "Recovered writing")
        #expect(try again.package.picture(name) == data)
        try await again.save(to: url)
        #expect(try ProjectPackage.open(url).project == pinned && ProjectPackage.open(url).notices == [])
        #expect(!again.hasUnsavedChanges)
        await again.close()
        #expect(desk.journals.isEmpty)
    }

    @Test("A picture that is removed for good leaves the board and the file together, and Undo brings back the place without it")
    func removedPicture() async throws {
        let (session, url) = try open(), data = Data("%PDF-1.7 invented".utf8)
        let name = try #require(AssetName(data: data, fileExtension: "pdf"))
        try session.addPin(.pdf(name), at: origin, bringing: [name: data])
        try await session.saveVersion(named: "Pinned")
        #expect(try await session.use(of: name) == PictureUse(timesInBook: 1, versions: 1))
        await #expect(throws: VersionFailure.pictures(.isShown)) { try await session.removePictures([name], fromBook: false) }
        try await session.removePictures([name], fromBook: true)
        #expect(session.project.board?.pins == [] && session.package.isRemoved(name))
        #expect(!FileManager.default.fileExists(atPath: url.appending(path: "assets/\(name)").path))
        session.undo()
        #expect(session.project.board?.pins.count == 1 && session.package.isRemoved(name))
    }

    @Test("Going back to a version brings its pins back. One from before the first pin leaves them alone")
    func versions() async throws {
        let (session, _) = try open()
        let without = try await session.saveVersion(named: "No board yet"), pin = try #require(try session.addPin(.note("One"), at: origin))
        try session.type(" More.")
        let with = try await session.saveVersion(named: "One pin")
        try session.updatePin(pin) { $0.shows = .note("Changed") }
        let old = try await session.contents(of: with)
        #expect(await session.changes(since: old).project == [.other], "It doesn't pass for nothing changed")
        try await session.restore(old, undoName: "Go back", keeping: "Before")
        #expect(session.project.board?.pin(pin)?.shows == .note("One"))
        let older = try await session.contents(of: without)
        try await session.restore(older, undoName: "Go back", keeping: "Before")
        #expect(session.project.board?.pin(pin)?.shows == .note("One") && !session.wholeText.contains(" More."))
        #expect(await session.changes(since: older).isEmpty)
    }

    /// The book as another Mac saved it, with a pin of its own there. Here the board is late.
    private func lateBoard(_ session: ProjectSession, _ url: URL) throws -> Data {
        var there = try ProjectPackage.open(url), ids = IdentityMaker()
        there.project.addPin(.note("From there"), at: origin, ids: &ids)
        try there.save()
        let board = url.appending(path: "board.json"), data = try Data(contentsOf: board)
        try FileManager.default.removeItem(at: board)
        #expect(session.reload(try ProjectPackage.open(url)))
        return data
    }

    @Test("A board that arrives while the author writes is taken in with the save, and no Undo takes it out", arguments: [false, true])
    func late(hadBoard: Bool) async throws {
        let (session, url) = try open()
        if hadBoard {
            try session.addPin(.note("Here"), at: origin)
            try await session.save(to: url)
        }
        let data = try lateBoard(session, url)
        #expect(session.package.notices.map(\.path) == ["board.json"] && session.project.board?.pins.count == (hadBoard ? 1 : nil))
        try session.type(" MINE")
        try data.write(to: url.appending(path: "board.json"))
        try await session.save(to: url)
        func isThere() -> Bool { session.project.board?.pins.last?.shows == .note("From there") }
        #expect(isThere() && session.package.notices == [])
        while session.undo() { #expect(isThere()) }
        while session.redo() { #expect(isThere()) }
        #expect(session.wholeText.contains("MINE"))
    }

    @Test("Pinning where a board is still to come waits for the author, who can keep what is here")
    func keepWhatIsHere() async throws {
        let (session, url) = try open(), data = try lateBoard(session, url)
        try session.addPin(.note("Mine"), at: origin)
        #expect(session.isHeldUp)
        await #expect(throws: PackageError.changedOnDisk) { try await session.save(to: url) }
        try await session.keepWhatIsHere(naming: "Kept")
        #expect(!session.isHeldUp && !session.hasUnsavedChanges)
        #expect(try ProjectPackage.open(url).project.board?.pins.map(\.shows) == [.note("Mine")])
        // The other one comes after all. It is shown, and what was kept is a version.
        try data.write(to: url.appending(path: "board.json"))
        try await session.goBack(to: ProjectPackage.open(url), keeping: "Mine")
        #expect(session.project.board?.pins.map(\.shows) == [.note("From there")])
        #expect(session.cameAfterAll?.isVersion == true)
        await session.close()
        #expect(desk.unnamedText() == "")
    }

    @Test("A chapter that is deleted leaves its title on its card, in the same undo", arguments: [false, true])
    func goneCard(isBoardLate: Bool) async throws {
        let (session, url) = try open(), chapter = try #require(session.chapters.last)
        try session.addPin(.card(.section(chapter)), at: origin)
        try session.change("Rename") { project, _ in try project.updateSection(chapter) { $0.title = "The last crossing" }; return nil }
        try await session.save(to: url)
        if isBoardLate { _ = try lateBoard(session, url) }
        let before = session.project
        try session.change("Delete chapter") { project, _ in _ = try project.deleteSection(chapter); return nil }
        let pin = try #require(session.project.board?.pins.first)
        #expect(session.project.belongings.shown(by: pin) == nil)
        // While another board is still to come, this one stays as it was. Deleting a chapter is no word about the board.
        #expect((pin.shows == .card(.section(chapter), name: "The last crossing")) == !isBoardLate && !session.isHeldUp)
        #expect(!isBoardLate || session.project.board == before.board)
        session.undo()
        #expect(session.project == before)
    }
}
