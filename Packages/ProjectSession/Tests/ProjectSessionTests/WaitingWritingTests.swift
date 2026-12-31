import Foundation
import InventedText
@testable import ProjectFile
import ProjectModel
import Testing
@testable import ProjectSession

/// Which unsaved writing belongs to which file (`JournalClaims.claim`). Every case ends in one of three ways: in its file, in
/// a project of its own, or waiting where the author sees it.
@Suite("Waiting writing", .serialized) @MainActor
struct WaitingWritingTests {
    let desk: Desk
    init() throws { desk = try Desk() }

    /// A book with writing that is only in its journal, and the app gone.
    private func crashed(_ words: String = " UNSAVED", as name: String = "Novel") async throws -> URL {
        let url = try desk.save(InventedText.novel(), as: name), session = try desk.open(url)
        try session.type(words, in: session.chapters[0])
        await session.flush()
        desk.letGo()
        return url
    }

    private func journal(_ number: Int = 0) -> URL { desk.folders.journals.appending(path: desk.journals.sorted()[number], directoryHint: .isDirectory) }

    /// What the app does when it starts, before the author does anything.
    private func launch() throws {
        desk.folders.tidy()
        for lost in desk.folders.strandedProjects() { _ = try OpenedProject.openMissing(lost.id, folders: desk.folders) }
        desk.letGo()
    }

    private func changeElsewhere(_ url: URL, _ words: String = "FROMTHERE ") throws {
        var other = try ProjectPackage.open(url), make = IdentityMaker()
        let id = try #require(other.project.outline.all.last { (other.project.sections[$0]?.length ?? 0) > 20 })
        try other.project.type(words, replacing: 0..<0, in: id, ids: &make)
        try other.save()
    }

    /// As if the file was on a drive that isn't connected.
    private func takeDriveAway(_ url: URL) throws -> URL {
        let away = URL(filePath: "/Volumes/Harbour \(UUID().uuidString)/Novel.project", directoryHint: .isDirectory)
        try JournalClaims.note(away, in: journal())
        try FileManager.default.removeItem(at: url)
        return away
    }

    // MARK: It can't be settled for now

    @Test("A journal that can't be read for now follows its book through saves and renames, and a copy never gets its writing", arguments: [false, true])
    func unreadable(isMovedFirst: Bool) async throws {
        let original = try desk.save(InventedText.novel(), as: "Novel"), first = desk.file("Copy"), second = desk.file("Copy again")
        try FileManager.default.copyItem(at: original, to: first)
        let before = try desk.open(first)
        try before.type(" UNSAVED", in: before.chapters[0])
        await before.flush()
        desk.letGo()
        var url = first
        if isMovedFirst {
            url = desk.file("Copy moved")
            try FileManager.default.moveItem(at: first, to: url)
        }
        let old = journal().appending(path: "journal")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: old.path)
        let session = try desk.open(url)
        #expect(session.waiting == [.unreadable])
        try session.type(" MORE", in: session.chapters[1])
        try await session.save(to: url)
        try FileManager.default.moveItem(at: url, to: second)
        session.fileMoved(to: second)
        try session.type(" STILL", in: session.chapters[1])
        try await session.save(to: second)
        await session.close()
        desk.letGo()

        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: old.path)
        #expect(!(try desk.open(original)).wholeText.contains("UNSAVED"))
        #expect(!desk.unnamedText().contains("UNSAVED"))
        let again = try desk.open(second)
        #expect(again.text(again.chapters[1]).contains("STILL"))
        #expect((again.wholeText + desk.unnamedText()).contains("UNSAVED"))
    }

    // MARK: Its drive is away

    @Test("Writing for a file on a drive that is away is in the library, and can be opened as a copy")
    func away() async throws {
        let url = try await crashed(), away = try takeDriveAway(url), before = try Data(contentsOf: journal().appending(path: "journal"))
        try launch()
        #expect(desk.folders.unnamedProjects().isEmpty, "The file may come back, so nothing is made of it unasked")
        let library = ProjectLibrary(folders: desk.folders)
        await library.refresh()
        let row = try #require(library.projects.first), writing = try #require(row.unsaved)
        #expect(library.projects.count == 1 && row.state == .missing(.driveIsAway) && writing.isNews && writing.place == .away)
        let words = row.words(app: "App")
        #expect(words.remedy == .openCopy && words.notes.contains { $0.text.contains("unsaved writing") })

        let copy = try await library.copyUnsaved(writing)
        #expect(try await library.copyUnsaved(writing) == copy, "Asked for twice, it is the same one")
        #expect(desk.unnamedText().contains("UNSAVED") && desk.folders.unnamedProjects() == [copy])
        desk.letGo()
        #expect(try Data(contentsOf: journal().appending(path: "journal")) == before && JournalClaims.isNoted(away, in: journal()), "It still waits for its file")
    }

    @Test("The author can throw away writing that waits, and it goes to the Trash as a project")
    func thrownAway() async throws {
        _ = try takeDriveAway(try await crashed())
        let library = ProjectLibrary(folders: desk.folders)
        await library.refresh()
        try await library.moveToTrash(try #require(library.projects.first).id, at: nil)
        #expect(library.projects.isEmpty && desk.journals.isEmpty)
        let trash = desk.folders.root.appending(path: "Thrown away"), name = try #require(try FileManager.default.contentsOfDirectory(atPath: trash.path).first)
        #expect(try ProjectPackage.open(trash.appending(path: name)).project.sections.values.contains { $0.plainText.contains("UNSAVED") })
    }

    @Test("Another file of the same project says that writing waits for the one that is away")
    func backup() async throws {
        let url = try await crashed(), copy = desk.file("Backup")
        try FileManager.default.copyItem(at: url, to: copy)
        _ = try takeDriveAway(url)
        let opened = try OpenedProject.open(copy, folders: desk.folders)
        guard case .elsewhere(let writing)? = opened.waiting.first else { Issue.record("Nothing said"); return }
        #expect(writing.place == .away && writing.explanation.contains("Harbour") && !ProjectSession(opened).wholeText.contains("UNSAVED"))
    }

    // MARK: Its file is somewhere else

    @Test("The file was moved aside and a copy stands in its place: that one says so, and nothing goes")
    func movedAside() async throws {
        let url = try await crashed(), aside = desk.file("Old/Novel")
        try FileManager.default.createDirectory(at: aside.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: url, to: aside)
        try FileManager.default.copyItem(at: aside, to: url)
        let opened = try OpenedProject.open(url, folders: desk.folders), session = ProjectSession(opened)
        guard case .elsewhere(let writing)? = opened.waiting.first else { Issue.record("Nothing said"); return }
        #expect(writing.explanation.contains("“Old”"))
        try session.type(" GOESON", in: session.chapters[1])
        try await session.save(to: url)
        await session.close()
        let library = ProjectLibrary(folders: desk.folders)
        await library.refresh()
        #expect(library.projects.map(\.unsaved?.isNews) == [true])
        // The one that was moved still gets its own.
        let own = try desk.open(aside)
        #expect(own.wholeText.contains("UNSAVED") && !own.wholeText.contains("GOESON"))
        desk.letGo()
        try FileManager.default.removeItem(at: aside)
        try launch()
        let again = try desk.open(url)
        #expect(again.wholeText.contains("GOESON"))
        #expect((again.wholeText + desk.unnamedText()).contains("UNSAVED"))
    }

    @Test("The file is in the Trash and a copy stands in its place: that one goes on with the writing")
    func inTrash() async throws {
        let url = try await crashed(), trash = desk.url.appending(path: ".Trash", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: url, to: trash.appending(path: "Novel.project"))
        try FileManager.default.copyItem(at: trash.appending(path: "Novel.project"), to: url)
        #expect(try desk.open(url).wholeText.contains("UNSAVED"))
        #expect(desk.folders.unnamedProjects().isEmpty && desk.journals.count == 1)
    }

    @Test("Writing for a file that is only in the Trash is in the library")
    func onlyInTrash() async throws {
        let url = try await crashed(), trash = desk.url.appending(path: ".Trash", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: url, to: trash.appending(path: "Novel.project"))
        try launch()
        let library = ProjectLibrary(folders: desk.folders)
        await library.refresh()
        let row = try #require(library.projects.first)
        #expect(row.state == .missing(.inTrash) && row.opensCopy)
    }

    // MARK: Its file is gone

    @Test("A book that was moved to another drive goes on with its writing")
    func otherDrive() async throws {
        let url = try await crashed(), there = desk.file("Elsewhere/Novel")
        try FileManager.default.createDirectory(at: there.deletingLastPathComponent(), withIntermediateDirectories: true)
        // To another drive means copied and deleted.
        try FileManager.default.copyItem(at: url, to: there)
        try FileManager.default.removeItem(at: url)
        #expect(try desk.open(there).wholeText.contains("UNSAVED"))
        #expect(desk.folders.unnamedProjects().isEmpty && desk.journals.count == 1)
    }

    @Test("The same with a book that another Mac changed after that: two projects")
    func otherDriveChanged() async throws {
        let url = try await crashed(), there = desk.file("Moved")
        try FileManager.default.copyItem(at: url, to: there)
        try FileManager.default.removeItem(at: url)
        try changeElsewhere(there)
        let session = try desk.open(there)
        #expect(session.wholeText.contains("FROMTHERE") && !session.wholeText.contains("UNSAVED") && desk.unnamedText().contains("UNSAVED"))
    }

    @Test("A second copy that this Mac knew never gets the writing of the first", arguments: [false, true])
    func secondCopy(isKnownFromLibrary: Bool) async throws {
        let first = try desk.save(InventedText.novel(), as: "Novel"), second = desk.file("Novel copy")
        try FileManager.default.copyItem(at: first, to: second)
        let one = try desk.open(first), two = try desk.open(second)
        if isKnownFromLibrary {
            let library = ProjectLibrary(folders: desk.folders)
            for url in [first, second] { await library.note(url, project: one.project.id, opened: .now) }
        } else {
            try two.type(" ONLYINTWO")
        }
        try one.type(" ONLYINONE")
        await one.flush()
        await two.flush()
        if isKnownFromLibrary { await two.close() }
        desk.letGo()
        try FileManager.default.removeItem(at: first)
        let third = desk.file("Third")
        if !isKnownFromLibrary { try FileManager.default.copyItem(at: second, to: third) }
        let session = try desk.open(isKnownFromLibrary ? second : third)
        #expect(!session.wholeText.contains("ONLYINONE") && desk.unnamedText().contains("ONLYINONE"))
    }

    @Test("Everything was saved, and then something deletes the file while the book is open", arguments: [false, true])
    func deletedAfterSaving(isQuitting: Bool) async throws {
        let url = try desk.save(InventedText.novel(), as: "Novel"), session = try desk.open(url)
        try session.type(" WRITTEN", in: session.chapters[0])
        try await session.save(to: url)
        await session.flush()
        try FileManager.default.removeItem(at: url)
        if isQuitting {
            #expect(await Departure.prepare([.init(session) { try await session.save(to: url) }]).isEmpty)
            await Departure.close([.init(session) {}])
        } else {
            #expect(await session.close() != nil)
        }
        desk.letGo()
        try launch()
        #expect(desk.unnamedText().contains("WRITTEN") && desk.folders.unnamedProjects().count == 1)
    }

    @Test("Closing a book whose file is there leaves nothing behind", arguments: [false, true])
    func closedAsAlways(isQuitting: Bool) async throws {
        let url = try desk.save(InventedText.novel(), as: "Novel"), session = try desk.open(url)
        try session.type(" WRITTEN")
        try await session.save(to: url)
        #expect(await Departure.prepare([.init(session) {}]).isEmpty)
        await session.close(isQuitting: isQuitting)
        #expect(desk.journals.isEmpty && desk.folders.unnamedProjects().isEmpty)
    }

    @Test("A number that a drive gave out again is another file")
    func sameNumber() async throws {
        let url = try desk.save(InventedText.novel(), as: "Novel"), identity = try #require(FileIdentity(of: url))
        let parts = identity.description.split(separator: " ")
        let other = try #require(FileIdentity("\(parts[0]) \(parts[1]) 12.0 \(parts[3])"))
        #expect(identity.isForGood && other != identity && other.find() == .gone && FileIdentity(identity.description) == identity)
        guard case .there(let found?) = identity.find() else { Issue.record("Not found"); return }
        #expect(URL(filePath: found).lastPathComponent == "Novel.project")
        #expect(FileIdentity("\(parts[0]) \(parts[1])") == nil, "The number alone doesn't decide")
    }

    // MARK: Leaving with a full disk

    @Test("Everything is in the journal and nothing can be written: the app can still be left, until something is typed")
    func leavingWhenFull() async throws {
        let url = try await crashed(), folders = [journal(), url.deletingLastPathComponent()]
        for folder in folders { try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path) }
        defer { for folder in folders { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) } }
        let session = try desk.open(url), book = Departure.Book(session) { throw CocoaError(.fileWriteOutOfSpace) }
        #expect(session.wholeText.contains("UNSAVED"))
        #expect(await Departure.prepare([book]).isEmpty, "every word is in the old journal")
        Departure.stay([book])
        try session.type(" NEW")
        #expect(await Departure.prepare([book]).count == 1)
        session.undo()
        #expect(session.isSafe)
    }

    // MARK: From an earlier build

    enum Earlier: CaseIterable { case nothingAtRisk, onlyOpened, renamed, renamedAndChanged, atRisk }

    @Test("Work of an earlier build makes an extra project only if something would be lost", arguments: Earlier.allCases)
    func earlier(_ what: Earlier) async throws {
        let url = try desk.save(InventedText.novel(), as: "Novel"), session = try desk.open(url)
        if what != .onlyOpened { try session.type(" OLDONE", in: session.chapters[0]) }
        if what == .nothingAtRisk { try await session.save(to: url) }
        await session.flush()
        desk.letGo()
        try desk.makeJournalsOld()
        var file = url
        if [.renamed, .renamedAndChanged].contains(what) {
            file = desk.file("Renamed")
            try FileManager.default.moveItem(at: url, to: file)
        }
        if what != .renamed { try changeElsewhere(file) }
        try launch()
        let again = try desk.open(file), isTwo = [.renamedAndChanged, .atRisk].contains(what)
        #expect(again.wholeText.contains("FROMTHERE") == (what != .renamed))
        #expect(desk.folders.unnamedProjects().count == (isTwo ? 1 : 0))
        if what != .onlyOpened { #expect((isTwo ? desk.unnamedText() : again.wholeText).contains("OLDONE")) }
    }

    // MARK: A draft that was given a name

    @Test("Killed between giving a project a name and removing its draft: no second project", arguments: [false, true])
    func namedAndKilled(isNoted: Bool) async throws {
        let session = try desk.new(), id = session.project.id, url = desk.file("Named"), kept = desk.url.appending(path: "kept")
        try session.type("EARLIER")
        try await session.saveUnnamed()
        let draft = desk.folders.draftFolder(id)
        if isNoted { try session.type(" LATER") }
        try FileManager.default.copyItem(at: draft, to: kept)
        try await session.save(to: url, isNewPlace: true)
        await session.flush()
        desk.letGo()
        try FileManager.default.moveItem(at: kept, to: draft)
        if isNoted { desk.folders.noteNamed(id, at: url, state: try ProjectPackage.open(desk.folders.draftFile(id)).savedState) }
        desk.folders.tidy()
        #expect(desk.folders.unnamedProjects().isEmpty)
        #expect(try desk.open(url).wholeText.contains("EARLIER"))
    }

    @Test("A draft the author wrote on in stays, although it once was given a name")
    func namedAndWrittenIn() async throws {
        let session = try desk.new(), id = session.project.id, url = desk.file("Named")
        try session.type("EARLIER")
        try await session.saveUnnamed()
        try FileManager.default.copyItem(at: desk.folders.draftFile(id), to: url)
        desk.folders.noteNamed(id, at: url, state: session.package.savedState)
        try session.type(" ONLYHERE")
        try await session.saveUnnamed()
        await session.close()
        desk.folders.tidy()
        _ = try desk.open(url)
        desk.letGo()
        #expect(desk.unnamedText().contains("ONLYHERE"))
    }

    @Test("A draft with writing of its own stays, whatever else has the same project")
    func draftOfItsOwn() async throws {
        let session = try desk.new(), url = desk.file("Named")
        try session.type("EARLIER")
        try await session.saveUnnamed()
        try FileManager.default.copyItem(at: desk.folders.draftFile(session.project.id), to: url)
        try session.type(" ONLYHERE")
        await session.flush()
        desk.letGo()
        _ = try desk.open(url)
        desk.folders.tidy()
        desk.letGo()
        #expect(desk.unnamedText().contains("ONLYHERE"))
    }

    // MARK: Versions with gaps

    @Test("Bringing back a version leaves what it could not hold as it is now", arguments: ["chapter", "story"])
    func versionWithGap(_ what: String) async throws {
        let url = try desk.save(InventedText.novel(), as: "Novel"), full = try ProjectPackage.open(url).project
        let lost = try #require(full.outline.all.last { (full.sections[$0]?.length ?? 0) > 20 })
        let path = url.appending(path: what == "story" ? "story.json" : "sections/\(lost).json"), aside = desk.url.appending(path: "aside")
        try FileManager.default.moveItem(at: path, to: aside)
        let session = try desk.open(url)
        try await session.saveVersion(named: "Half")
        await session.close()
        if !FileManager.default.fileExists(atPath: path.path) { try FileManager.default.moveItem(at: aside, to: path) }
        let again = try desk.open(url)
        try again.type(" SINCE", in: again.chapters[0])
        let version = try #require(again.package.versions().versions.last { $0.name == "Half" })
        try await again.restore(try await again.contents(of: version), undoName: "Bring back", keeping: "Before")
        #expect(!again.wholeText.contains("SINCE"), "What the version has is as it was")
        #expect(again.project.sections[lost] == full.sections[lost] && again.project.items == full.items)
        #expect(again.project.problems() == [])
    }
}
