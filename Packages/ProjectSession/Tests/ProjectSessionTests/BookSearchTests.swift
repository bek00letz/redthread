import Foundation
import InventedText
import ProjectModel
import Testing
@testable import ProjectSession

/// What the bar and the list show, without either of them.
@MainActor
@Suite("Finding and replacing in a window")
struct BookSearchTests {
    let desk: Desk
    let session: ProjectSession
    let search: BookSearch
    let crossing: SectionID

    init() throws {
        desk = try Desk()
        session = try desk.open(try desk.save(try InventedText.tides().project, as: "Ferry"))
        search = BookSearch(session)
        crossing = session.project.outline[.body][0].section
    }

    private func settle(_ what: String = "", _ isTrue: () -> Bool, _ place: SourceLocation = #_sourceLocation) async {
        let end = ContinuousClock.now + .seconds(10)
        var looks = 0
        // Hundreds of tests share the main thread, so time alone can pass without a single look.
        while !isTrue(), .now < end || looks < 500 {
            looks += 1
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(isTrue(), "\(what)", sourceLocation: place)
    }

    private func at(_ position: Int) -> BookSearch.Place { .init(section: crossing, range: position..<position) }

    @Test func beginsWhereTheAuthorIsAndGoesAround() async throws {
        var arrived: [Int] = []
        search.onArrive = { arrived.append($0.range.lowerBound) }
        search.open(.page(crossing), at: at(200))
        search.look(for: FindQuery("tide"))
        await settle { search.result.matches.count == 8 }
        #expect(search.current == 2 || search.current == 1)
        let first = try #require(search.current)
        #expect(arrived.count == 1)
        for _ in 0..<8 { search.step(true) }
        #expect(search.current == first && arrived.count == 9)
        search.step(false, from: at(0))
        #expect(search.current == 7, "Before the first comes the last")
        search.step(true, from: at(0))
        #expect(search.current == 0)
        // Another query begins again from where the author was, not from the last one shown.
        search.look(for: FindQuery("the high tide"))
        await settle { search.result.matches.count == 2 }
        #expect(search.current == 0)
        search.close()
        #expect(search.result.matches.isEmpty && !search.isOpen)
    }

    @Test func followsWhatIsWritten() async throws {
        search.open(.project, at: at(0), isReplacing: true)
        search.look(for: FindQuery("tide"))
        search.replace(with: "wave")
        await settle { search.plan?.count == 14 }
        search.go(to: 3)
        let out = search.result.matches[4].id, now = search.result.matches[3].id
        search.leaveOut([out], true)
        #expect(search.plan?.count == 13)
        try session.change("Typing") { [crossing] project, ids in
            try project.type("A low tide. ", replacing: 0..<0, in: crossing, ids: &ids)
            return nil
        }
        await settle("The list follows") { search.plan?.count == 14 }
        #expect(search.currentMatch?.id == now && search.current == 4)
        #expect(search.leftOut == [out])
        #expect(search.scope == .project)
    }

    @Test func replacesOneAfterTheOther() async throws {
        let before = session.project
        search.open(.page(crossing), at: at(0), isReplacing: true)
        search.look(for: FindQuery("tide"))
        // The new words have the old ones in them, and are still not found again as the next.
        search.replace(with: "tidewater")
        await settle { search.current == 0 }
        var arrived = 0
        search.onArrive = { _ in arrived += 1 }
        for count in 1...3 {
            try search.replaceCurrent(undoName: "Replace")
            await settle { arrived == count }
            #expect(search.current == count)
        }
        #expect(session.text(crossing).hasPrefix("Tidewater first"))
        #expect(session.text(crossing).contains("the tidewater would wait"))
        // The author went somewhere else, so the first press only shows what it is about.
        let text = session.project
        try search.replaceCurrent(undoName: "Replace", from: at(0))
        #expect(session.project == text && search.current == 0)
        for _ in 0..<3 { session.undo() }
        #expect(session.project == before)
    }

    @Test func replacesAllThatIsTicked() async throws {
        search.open(.project, at: at(0), isReplacing: true)
        search.look(for: FindQuery("tide"))
        search.replace(with: "wave")
        await settle { search.plan?.count == 14 }
        search.leaveOut([try #require(search.result.matches.first).id], true)
        #expect(try await search.replaceAll(undoName: { "Replace \($0)" }, keeping: "Before") == 13)
        #expect(UndoWords.title("Undo", session.undoName) == "Undo replace 13")
        await settle { search.result.matches.count == 1 }
        #expect(search.leftOut.count == 1 && search.plan?.count == 0)
        #expect(try await search.replaceAll(undoName: { "Replace \($0)" }, keeping: "Before") == 0)
        session.undo()
        await settle("Undo brings the list back") { search.result.matches.count == 14 }
    }

    @Test func refusesWhenTheListIsOlderThanTheText() async throws {
        search.open(.project, at: at(0), isReplacing: true)
        search.look(for: FindQuery("tide"))
        search.replace(with: "wave")
        await settle { search.plan?.count == 14 }
        try session.change("Typing") { [crossing] project, ids in
            try project.type("Low ", replacing: 0..<0, in: crossing, ids: &ids)
            return nil
        }
        let before = session.project
        await #expect(throws: VersionFailure.textChanged) { try await search.replaceAll(undoName: { "Replace \($0)" }, keeping: "Before") }
        #expect(session.project == before && !search.isAtWork)
    }

    @Test func anEmptyFieldDecidesNothing() async throws {
        search.open(.project, at: at(0), isReplacing: true)
        search.look(for: FindQuery("tide"))
        await settle { search.result.matches.count == 14 }
        #expect(search.plan == nil && search.verb == "Replace")
        #expect(FoundSentence(0, in: search.result, search.plan).state == .found)
        let before = session.project
        #expect(try await search.replaceAll(undoName: { "\($0)" }, keeping: "Before") == 0)
        #expect(session.project == before)

        // Typing something and deleting it again leaves it at that.
        search.replace(with: "wave")
        #expect(search.plan?.count == 14)
        search.replace(with: "")
        #expect(search.plan == nil)

        search.remove(true)
        #expect(search.plan?.count == 14 && search.verb == "Remove" && search.versionName == "Before removing “tide”")
        #expect(search.plan?.summary == "“tide” is removed, “Tide” is removed, “TIDE” is removed")
        #expect(FoundSentence(0, in: search.result, search.plan).state == .takenOut)
        // New words are the end of removing, and so is putting the replacing away.
        search.replace(with: "wave")
        #expect(!search.isRemoving && search.verb == "Replace")
        search.remove(true)
        #expect(!search.isRemoving)
        search.replace(with: "")
        search.remove(true)
        search.show(isReplacing: false)
        search.show(isReplacing: true)
        #expect(search.plan == nil)

        search.remove(true)
        #expect(try await search.replaceAll(undoName: { "\(search.verb) \($0)" }, keeping: search.versionName) == 14)
        #expect(session.undoName == "Remove 14")
        await settle { search.result.matches.isEmpty }
        session.undo()
        #expect(session.project == before)
    }

    @Test func saysWhatIsGoingOn() async throws {
        #expect(search.status == "")
        search.open(.project, at: at(0), isReplacing: true)
        search.look(for: FindQuery("tide"))
        await settle { search.result.matches.count == 14 }
        #expect(search.status == "14 found")
        search.replace(with: "wave")
        #expect(search.plan?.summary == "“tide” becomes “wave”, “Tide” becomes “Wave”, “TIDE” becomes “WAVE”")
        let note = try #require(search.result.matches.firstIndex { if case .footnote = $0.text.kind { true } else { false } })
        search.go(to: note)
        #expect(search.status == "\(note + 1) of 14" && search.placeOfCurrent == "Footnote 1")
        #expect(search.versionName == "Before replacing “tide”")
        search.look(for: FindQuery("TIDES", matchesCase: true, wholeWords: true))
        await settle { search.status == "Nothing found" }
        #expect(search.nothingFound(in: "this project") == "“TIDES” isn’t in this project. Match case and Whole words are on.")
    }
}
