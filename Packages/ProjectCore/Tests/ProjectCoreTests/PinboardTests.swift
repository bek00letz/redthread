import Foundation
@testable import ProjectFile
@testable import ProjectModel
import Testing

/// What the pinboard is and what can be done with it. `RandomPins` does the same at random.
@Suite("Pinboard")
struct PinboardTests {
    var project: Project
    var ids = IdentityMaker.repeatable(41)
    let chapter: SectionID, mara: ItemID, tomas: ItemID

    init() throws {
        project = Project(id: ids.make(), title: "The Salt Ferry")
        chapter = try project.addSection(role: .chapter, title: "The chart", ids: &ids)
        try project.type("One. Two. Three.", replacing: 0..<0, in: chapter, ids: &ids)
        mara = project.addItem("Mara", foundAs: .person, ids: &ids)
        tomas = project.addItem("Tomas", foundAs: .person, ids: &ids)
    }

    @discardableResult
    private mutating func note(_ words: ExactString, _ subjects: [Subject] = [], x: Double = 0) -> PinID {
        project.addPin(.note(words), at: PinPlace(x: x, y: 0), belongingTo: subjects, ids: &ids)
    }

    private func owners(_ pin: PinID) throws -> [Subject] { project.belongings.owners(of: try #require(project.board?.pin(pin))) }

    @Test("There is a board from the first pin on, and it stays when the last pin goes")
    mutating func firstAndLast() throws {
        #expect(project.board == nil && project.problems() == [])
        let one = note("One"), two = note("Two", x: 300)
        try project.tiePins(one, two, ids: &ids)
        try project.removePins([one])
        #expect(project.board?.pins.map(\.id) == [two] && project.board?.threads == [], "The thread goes with the pin")
        try project.removePins([two])
        #expect(project.board?.isEmpty == true && project.problems() == [])
        #expect(throws: EditError.noSuchPin) { try project.removePins([two]) }
    }

    @Test("Undo takes back a pin with everything it had. Only the empty board stays")
    mutating func undo() throws {
        var history = ProjectHistory()
        let before = project
        history.record("Pin", before: project)
        let pin = note("One", [.item(mara)])
        history.record("Take off", before: project)
        let pinned = project
        try project.removePins([pin])
        _ = history.undo(&project)
        #expect(project == pinned)
        _ = history.undo(&project)
        #expect(project.board == Pinboard() && project.sections == before.sections && project.items == before.items)
        #expect(history.future.last?.changesNothing(in: pinned) == true)
        _ = history.redo(&project)
        #expect(project == pinned)
    }

    @Test("Several move as one change, and one that isn't there moves none")
    mutating func moves() throws {
        let one = note("One"), two = note("Two"), before = project.board
        #expect(throws: EditError.noSuchPin) { try project.movePins([one: PinPlace(x: 5, y: 5), ids.make(): PinPlace(x: 1, y: 1)]) }
        #expect(project.board == before)
        try project.movePins([one: PinPlace(x: 5.004, y: -7.126), two: PinPlace(x: .nan, y: .infinity)])
        #expect(project.board?.pin(one)?.at == PinPlace(x: 5, y: -7.13) && project.board?.pin(two)?.at == PinPlace(x: 0, y: 0))
        try project.bringPinsToFront([one])
        #expect(project.board?.pins.map(\.id) == [two, one])
    }

    @Test("A person on the board is the same one, so a new name and joining show by themselves")
    mutating func card() throws {
        let pin = project.addPin(.card(.item(mara)), at: PinPlace(x: 0, y: 0), ids: &ids), board = project.board
        func shown() throws -> Subject? { project.belongings.shown(by: try #require(project.board?.pin(pin))) }
        #expect(try shown() == .item(mara) && project.board?.pin(pin)?.shows == .card(.item(mara), name: "Mara"))
        try project.updateItem(mara) { $0.name = "Maren" }
        #expect(project.board == board, "A new name is no change of the board")
        let apart = project.items
        try project.joinItems(tomas, mara)
        #expect(try shown() == .item(tomas) && project.board == board)
        project.items = apart
        #expect(try shown() == .item(mara))
        // Gone, however that came about. The card stays, with the last name.
        let before = project
        project.items.removeAll { $0.id == before.items[0].id }
        project.keepNamesOfGone(since: before)
        #expect(try shown() == nil && project.board?.pin(pin)?.shows == .card(.item(mara), name: "Maren"))
        project.items = before.items
        #expect(try shown() == .item(mara), "And theirs again when they are back")
        // Belonging to somebody is something else than being their card, and a thread is neither.
        let idea = note("She can't swim")
        try project.tiePins(idea, pin, label: "since the fire", ids: &ids)
        #expect(try owners(idea) == [] && project.belongings.pins(of: .item(mara)) == [])
        try project.givePin(idea, to: .item(mara))
        #expect(project.belongings.pins(of: .item(mara)).map(\.id) == [idea])
    }

    @Test("A scene on the board keeps its title when it is deleted, and shows the scene it was joined to")
    mutating func sceneCard() throws {
        let scene = try project.splitScene(at: 5, in: chapter, ids: &ids)
        let pin = project.addPin(.card(.scene(scene)), at: PinPlace(x: 0, y: 0), ids: &ids)
        try project.updateScene(scene) { $0.title = "The crossing" }
        let before = project
        try project.joinSceneToPrevious(scene)
        #expect(project.belongings.shown(by: try #require(project.board?.pin(pin))) != nil)
        project = before
        _ = try project.deleteScene(scene, ids: &ids)
        project.keepNamesOfGone(since: before)
        #expect(project.board?.pin(pin)?.shows == .card(.scene(scene), name: "The crossing"))
        #expect(project.belongings.shown(by: try #require(project.board?.pin(pin))) == nil)
    }

    @Test("A tie of a kind this version doesn't know is no thread, and goes only with one of its pins")
    mutating func unknownTie() throws {
        let one = note("One"), two = note("Two"), three = note("Three")
        var board = try #require(project.board)
        let json = try JSON(data: Data("""
        {"id": "\(UUID().uuidString.lowercased())", "from": "\(one)", "to": "\(two)", "type": "because", "weight": 2.50}
        """.utf8))
        let tie = try PinThread(json: json, place: "test")
        #expect(tie.json == json)
        board.ties.append(tie)
        project.board = board
        #expect(project.board?.threads == [] && project.board?.isEmpty == false)
        #expect(throws: EditError.noSuchThread) { try project.removeThreads([tie.id]) }
        #expect(throws: EditError.noSuchThread) { try project.labelThread(tie.id, "no") }
        // A thread between the same two is one of its own.
        let thread = try project.tiePins(two, one, ids: &ids)
        #expect(project.board?.threads.map(\.id) == [thread] && project.problems() == [])
        try project.removeThreads([thread])
        try project.removePins([three])
        #expect(try project.throughFiles().0.board?.ties == [tie])
        try project.removePins([one])
        #expect(project.board?.ties == [])
    }

    // MARK: Whom it belongs to

    @Test("Joining two people brings their pins together, and separating them gives each their own again")
    mutating func people() throws {
        let hers = note("Hers", [.item(mara)]), his = note("His", [.item(tomas)]), both = note("Both", [.item(tomas), .item(mara)])
        let apart = project.items
        try project.joinItems(mara, tomas)
        #expect(try owners(his) == [.item(mara)] && owners(hers) == [.item(mara)] && owners(both) == [.item(mara)])
        #expect(project.belongings.pins(of: .item(tomas)).map(\.id) == [hers, his, both], "Whoever still knows the old identity is led there")
        // To give it to either is to give it to both.
        let given = project
        try project.givePin(his, to: .item(mara))
        #expect(project == given)
        project.items = apart
        #expect(try owners(his) == [.item(tomas)] && owners(hers) == [.item(mara)] && owners(both) == [.item(tomas), .item(mara)])
        project = given
        try project.takePin(both, from: .item(mara))
        #expect(try owners(both) == [])
        project.items = apart
        #expect(try owners(both) == [], "They were one person when it was taken away")
    }

    @Test("Somebody who is gone leaves the pin, and it belongs to them again if they come back")
    mutating func gone() throws {
        let scene = try project.splitScene(at: 5, in: chapter, ids: &ids), place = project.addItem("The mill", foundAs: .place, ids: &ids)
        let pin = note("Tide table", [.item(mara), .scene(scene), .item(place), .section(chapter)]), whole = project
        project.items = whole.items.filter { $0.id == tomas }
        #expect(try owners(pin) == [.scene(scene), .section(chapter)])
        _ = try project.deleteScene(scene, ids: &ids)
        #expect(try owners(pin) == [.section(chapter)])
        try project.deleteSection(chapter)
        #expect(try owners(pin) == [] && project.board == whole.board, "Nothing touched the board")
        #expect(project.problems() == [])
        #expect(throws: EditError.noSuchOwner) { try project.givePin(pin, to: .item(mara)) }
        project.items = whole.items
        try project.restoreSection(chapter, from: whole, ids: &ids)
        #expect(try owners(pin) == [.item(mara), .scene(scene), .item(place), .section(chapter)])
    }

    @Test("A scene that is moved, joined or cut and pasted keeps its pins")
    mutating func scenes() throws {
        let first = try project.splitScene(at: 5, in: chapter, ids: &ids), second = try project.splitScene(at: 11, in: chapter, ids: &ids)
        let pin = note("Tide table", [.scene(second)]), other = try project.addSection(role: .chapter, ids: &ids)
        try project.moveScene(second, to: other, at: 0, ids: &ids)
        #expect(try owners(pin) == [.scene(second)])
        try project.moveScene(second, to: chapter, at: 2, ids: &ids)
        let apart = project
        try project.joinSceneToPrevious(second)
        #expect(try owners(pin) == [.scene(first)])
        try project.joinSceneToPrevious(first)
        #expect(try owners(pin) == [.scene(try #require(project.sections[chapter]?.scenes.first).id)])
        // Words before the first scene belong to the chapter, and so does a scene that is joined to them.
        project = apart
        let section = try #require(project.sections[chapter])
        try project.setSection(ProjectSection(header: section.header, opening: section.scenes[0].blocks, scenes: Array(section.scenes.dropFirst(2))))
        try project.joinSceneToPrevious(second)
        #expect(try owners(pin) == [.section(chapter)])
        project = apart
        let length = try #require(project.sections[chapter]).length
        let taken = try project.cut(0..<(length - 1), in: chapter, ids: &ids)
        try project.paste(taken, replacing: 0..<0, in: other, ids: &ids)
        #expect(try owners(pin) == [.scene(second)])
    }

    @Test("Nothing on the board is text of the book")
    mutating func notTheStory() throws {
        let own = note("Mara Mara Mara", [.item(mara)])
        let clipping = project.addPin(.clipping("Mara", source: "Mara"), at: PinPlace(x: 0, y: 0), ids: &ids)
        try project.tiePins(own, clipping, label: "Mara again", ids: &ids)
        var without = project
        without.board = nil
        #expect(project.wordCount == without.wordCount)
        // A rename offers the author's own words, apart from the book, and never somebody else's.
        let pinned = project.texts.filter { !without.texts.contains($0) }
        #expect(pinned.map(\.text) == ["Mara Mara Mara", "Mara again"] && pinned.allSatisfy(\.place.isNote))
        #expect(project.texts.filter { !pinned.contains($0) } == without.texts)
        #expect(!project.isUntouched)
    }

    // MARK: Pictures

    @Test("A picture that is removed for good goes off the board as well, with its threads")
    mutating func removedPicture() throws {
        let name = try #require(AssetName(data: smallPicture(1), fileExtension: "png")), note = note("Stays")
        let pin = project.addPin(.picture(name, name: "The mill"), at: PinPlace(x: 0, y: 0), ids: &ids)
        try project.tiePins(pin, note, ids: &ids)
        #expect(project.count(of: name) == 1 && project.pictures == [name])
        var history = ProjectHistory()
        history.record("Remove", before: project)
        try project.removePicture(name, ids: &ids)
        #expect(project.board?.pins.map(\.id) == [note] && project.board?.threads == [] && project.pictures == [])
        #expect(history.pictures == [name], "Undo could show it again")
    }
}
