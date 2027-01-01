import Foundation
import InventedText
import ProjectFile
import ProjectModel
import Testing
@testable import ProjectSession

/// What the author wrote is in a file they can open, in a project without a name, or in the Trash. Never nowhere.
@Suite("Nothing is lost") @MainActor
struct NothingLostTests {
    let desk: Desk
    init() throws { desk = try Desk() }

    /// A novel, and the same one with two more words in one chapter, saved by another Mac.
    private func novelChangedElsewhere(in number: Int = 1) throws -> (here: URL, there: URL, chapter: SectionID) {
        let here = try desk.save(InventedText.novel(), as: "Novel"), there = desk.file("There")
        try FileManager.default.copyItem(at: here, to: there)
        var other = try ProjectPackage.open(there), ids = IdentityMaker()
        let chapter = other.project.outline.all.filter { (other.project.sections[$0]?.length ?? 0) > 20 }[number]
        try other.project.type("FROMTHERE ", replacing: 0..<0, in: chapter, ids: &ids)
        try other.save()
        return (here, there, chapter)
    }

    private func replace(_ path: String, of url: URL, with other: URL) throws {
        try FileManager.default.removeItem(at: url.appending(path: path))
        try FileManager.default.copyItem(at: other.appending(path: path), to: url.appending(path: path))
    }

    // MARK: Files that arrive late

    enum Gap: String, CaseIterable { case missing, unreadable, empty }

    @Test("A chapter that arrives after the book was opened stays in it", arguments: Gap.allCases, [false, true])
    func lateChapter(_ gap: Gap, isSavedFirst: Bool) async throws {
        let url = try desk.save(InventedText.novel(), as: "Novel")
        let full = try ProjectPackage.open(url).project
        let ids = full.outline.all.filter { (full.sections[$0]?.length ?? 0) > 20 }, late = ids[1], other = ids[0]
        let file = url.appending(path: "sections/\(late).json"), waiting = desk.url.appending(path: "late.json")
        try FileManager.default.copyItem(at: file, to: waiting)
        switch gap {
        case .missing: try FileManager.default.removeItem(at: file)
        case .unreadable: try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
        case .empty: try Data().write(to: file)
        }
        let session = try desk.open(url)
        #expect(session.project.sections[late] == nil)
        try session.type(" Written meanwhile.", in: other)
        await session.flush()
        if isSavedFirst { try await session.save(to: url) }
        try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.copyItem(at: waiting, to: file)
        if isSavedFirst {
            try session.type(" And more.", in: other)
            try await session.save(to: url)
            #expect(session.project.sections[late] == full.sections[late], "It is in the open book")
            while session.undo() {}
            #expect(session.project == full, "Undo doesn't take it out again")
            while session.redo() {}
            await session.close()
        } else {
            await desk.crash(session)
        }

        let again = try desk.open(url)
        #expect(again.project.sections[late] == full.sections[late] && again.text(other).contains("Written meanwhile."))
        try again.type(" More.", in: other)
        try await again.save(to: url)
        await again.close()
        #expect(try ProjectPackage.open(url).project.sections[late] == full.sections[late])
        #expect(try ProjectPackage.open(url).project.outline == full.outline)
        #expect(desk.folders.unnamedProjects().isEmpty && desk.journals.isEmpty)
    }

    @Test("Notes about the story that arrive late are not replaced by empty ones")
    func lateStory() async throws {
        var full = try InventedText.novel(), ids = IdentityMaker()
        full.addItem("Mara", ids: &ids)
        let url = try desk.save(full, as: "Novel"), file = url.appending(path: "story.json")
        let data = try Data(contentsOf: file)
        try FileManager.default.removeItem(at: file)
        let session = try desk.open(url)
        try session.type(" New.")
        try await session.save(to: url)
        #expect(!FileManager.default.fileExists(atPath: file.path), "An empty file would win over the one on its way")
        try data.write(to: file)
        try session.type(" Newer.")
        try await session.save(to: url)
        #expect(session.project.items == full.items)
        #expect(try ProjectPackage.open(url).project.items == full.items)
        await session.close()
    }

    @Test("A chapter another Mac changed, here before its manifest, is not overwritten by recovered writing")
    func newerChapter() async throws {
        let (url, there, chapter) = try novelChangedElsewhere()
        let session = try desk.open(url), mine = session.chapters[0]
        try session.type(" FROMHERE", in: mine)
        await session.flush()
        await desk.crash(session)
        try replace("sections/\(chapter).json", of: url, with: there)

        let again = try desk.open(url)
        #expect(again.text(chapter).contains("FROMTHERE"))
        try again.type(" More.", in: mine)
        try await again.save(to: url)
        await again.close()
        #expect(try ProjectPackage.open(url).project.sections[chapter]?.plainText.contains("FROMTHERE") == true)
        #expect(desk.unnamedText().contains("FROMHERE"))
    }

    @Test("The same while the book is open")
    func newerWhileOpen() async throws {
        let (url, there, chapter) = try novelChangedElsewhere()
        let session = try desk.open(url)
        try session.type(" FROMHERE", in: session.chapters[0])
        try replace("sections/\(chapter).json", of: url, with: there)
        await #expect(throws: PackageError.changedOnDisk) { try await session.save(to: url) }
        await session.close()
        let again = try desk.open(url)
        try again.type(" More.", in: again.chapters[0])
        try await again.save(to: url)
        #expect(try ProjectPackage.open(url).project.sections[chapter]?.plainText.contains("FROMTHERE") == true)
        #expect(desk.unnamedText().contains("FROMHERE"))
        await again.close()
    }

    // MARK: The way out

    enum Trouble: String, CaseIterable { case gone, changed, renamed, renamedUnnoticed }

    @Test("Save a copy works in every situation in which it is offered", arguments: Trouble.allCases)
    func copy(_ trouble: Trouble) async throws {
        let url = try desk.save(InventedText.novel(), as: "Novel")
        let session = try desk.open(url)
        try await session.saveVersion(named: "Early")
        try session.type(" NEWWORDS")
        switch trouble {
        case .gone:
            try FileManager.default.removeItem(at: url)
            await #expect(throws: PackageError.fileIsGone) { try await session.save(to: url) }
        case .changed:
            var other = try ProjectPackage.open(url)
            other.project.title = "Changed elsewhere"
            try other.save()
            await #expect(throws: PackageError.changedOnDisk) { try await session.save(to: url) }
        case .renamed, .renamedUnnoticed:
            try FileManager.default.moveItem(at: url, to: desk.file("Renamed"))
            if trouble == .renamed { session.fileMoved(to: desk.file("Renamed")) }
        }
        try await session.save(to: desk.file("Copy"), isNewPlace: true)
        let copy = try ProjectPackage.open(desk.file("Copy"))
        #expect(copy.project == session.project && copy.notices.isEmpty)
        #expect(copy.versions().versions.count == (trouble == .changed || trouble == .renamed ? 1 : 0))
        #expect(session.package.location?.lastPathComponent == "Copy.project" && !session.hasUnsavedChanges)
        await session.close()
        #expect(desk.journals.isEmpty)
    }

    @Test("Choosing the place of a file that was changed elsewhere keeps the other state as a version")
    func sameplace() async throws {
        let (url, there, _) = try novelChangedElsewhere()
        let session = try desk.open(url)
        try session.type(" FROMHERE")
        try FileManager.default.removeItem(at: url)
        try FileManager.default.copyItem(at: there, to: url)
        try await session.save(to: url, isNewPlace: true)
        let saved = try ProjectPackage.open(url), version = try #require(saved.versions().versions.first)
        #expect(saved.project == session.project)
        #expect(try saved.project(in: version).project == ProjectPackage.open(there).project)
        await session.close()
    }

    @Test("Closing the window of a book whose file is gone makes a project without a name of it")
    func closeWhenGone() async throws {
        let url = try desk.save(InventedText.novel(), as: "Novel")
        let session = try desk.open(url)
        try session.type(" STILLHERE")
        try FileManager.default.removeItem(at: url)
        await #expect(throws: PackageError.fileIsGone) { try await session.save(to: url) }
        let made = try #require(await session.close())
        #expect(made != session.project.id && desk.journals.isEmpty)
        let library = ProjectLibrary(folders: desk.folders)
        await library.refresh()
        #expect(library.projects.map(\.state) == [.unnamed])
        #expect(desk.unnamedText().contains("STILLHERE"))
    }

    @Test("Another project was put where the open book was: closing keeps the book, saved or not", arguments: [false, true], [false, true])
    func closeWhenReplaced(isSaved: Bool, isQuitting: Bool) async throws {
        let url = try desk.save(InventedText.novel(), as: "Novel"), session = try desk.open(url)
        try session.type(" STILLHERE")
        if isSaved { try await session.save(to: url) }
        await session.flush()
        try FileManager.default.removeItem(at: url)
        var ids = IdentityMaker()
        let other = try InventedText.novel().duplicated(ids: &ids)
        _ = try desk.save(other, as: "Novel")
        let made = await session.close(isQuitting: isQuitting)
        #expect((made == nil) == isQuitting)
        desk.letGo()
        let library = ProjectLibrary(folders: desk.folders)
        await library.refresh()
        #expect(library.projects.contains { isQuitting ? $0.unsaved != nil : $0.state == .unnamed }, "The author sees it")
        if isQuitting { _ = try await library.copyUnsaved(try #require(library.projects.compactMap(\.unsaved).first)) }
        desk.letGo()
        #expect(desk.unnamedText().contains("STILLHERE"))
        #expect(try ProjectPackage.open(url).project == other, "What is there now is somebody else's")
    }

    @Test("Another Mac's newer state of the same book is no reason to keep a second one")
    func closeWhenNewer() async throws {
        let url = try desk.save(InventedText.novel(), as: "Novel"), session = try desk.open(url)
        try session.type(" HERE")
        try await session.save(to: url)
        var there = try ProjectPackage.open(url)
        there.project.title = "Newer"
        try there.save()
        #expect(await session.close() == nil)
        #expect(desk.journals.isEmpty && desk.folders.unnamedProjects().isEmpty)
    }

    // MARK: Journals

    @Test("A journal that can't be read is not an empty one")
    func unreadableJournal() async throws {
        let session = try desk.new(), id = session.project.id
        try session.type("The first page.")
        await session.flush()
        await desk.crash(session)
        let journal = desk.folders.journals.appending(path: "\(id)/journal")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: journal.path)
        #expect(throws: OpeningFailure.unreadable) { try OpenedProject.openUnnamed(id, folders: desk.folders) }
        desk.folders.tidy()
        let library = ProjectLibrary(folders: desk.folders)
        await library.refresh()
        #expect(library.projects.map(\.state) == [.damaged(.everything)], "It is shown, so the author can decide")
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: journal.path)
        #expect(desk.unnamedText() == "The first page.\n")
    }

    @Test("A named book opens although its journal can't be read, and offers the writing when it can")
    func unreadableJournalOfABook() async throws {
        let url = try desk.save(InventedText.novel(), as: "Novel")
        let session = try desk.open(url), id = session.project.id
        try session.type(" WAITING")
        await session.flush()
        await desk.crash(session)
        let journal = desk.folders.journals.appending(path: "\(id)/journal")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: journal.path)
        let opened = try OpenedProject.open(url, folders: desk.folders), again = ProjectSession(opened)
        #expect(opened.waiting == [.unreadable])
        try again.type(" LATER")
        try await again.save(to: url)
        await again.close()
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: journal.path)
        let third = try desk.open(url)
        #expect((third.wholeText + desk.unnamedText()).contains("WAITING") && third.wholeText.contains("LATER"))
        await third.close()
    }

    @Test("One damaged byte costs one record, and the journal is set aside whole", arguments: ["first", "last", "header"])
    func damagedByte(_ place: String) async throws {
        let session = try desk.new(), id = session.project.id, chapter = session.firstChapter
        try session.type("FIRSTPAGE of the book.")
        await session.flush()
        session.endRun()
        try session.type(" SECONDPAGE.")
        await session.flush()
        await desk.crash(session)
        let journal = desk.folders.journals.appending(path: "\(id)/journal")
        var bytes = try Data(contentsOf: journal)
        let at = switch place { case "first": 100; case "header": 66; default: bytes.count - 20 }
        bytes[at] ^= 0x41
        try bytes.write(to: journal)
        let opened = try #require(try OpenedProject.openUnnamed(id, folders: desk.folders)), again = ProjectSession(opened)
        #expect(again.text(chapter).contains("FIRSTPAGE") && again.project.id == id)
        #expect(again.text(chapter).contains("SECONDPAGE") == (place != "last"))
        guard case .damaged(let place)? = opened.waiting.first else { Issue.record("Nothing was set aside"); return }
        let aside = place.appending(path: "journal")
        #expect(try Data(contentsOf: aside) == bytes)
        await again.close(discarding: true)
        #expect(try Data(contentsOf: aside) == bytes)
    }

    enum OldCase: CaseIterable { case ordinary, late, changedElsewhere, gone, unnamed }

    /// The app that wrote it knew less, so more of it has to be worked out.
    @Test("Unsaved writing from an earlier build of the app comes back", arguments: OldCase.allCases)
    func oldJournal(_ old: OldCase) async throws {
        let (url, there, chapter) = try novelChangedElsewhere(), full = try ProjectPackage.open(url).project
        let late = "sections/\(chapter).json", waiting = desk.url.appending(path: "late.json")
        if old == .late { try FileManager.default.moveItem(at: url.appending(path: late), to: waiting) }
        let session = old == .unnamed ? try desk.new() : try desk.open(url)
        try session.type(" FROMBEFORE")
        await session.flush()
        await desk.crash(session)
        try desk.makeJournalsOld()
        switch old {
        case .ordinary, .unnamed: break
        case .late: try FileManager.default.moveItem(at: waiting, to: url.appending(path: late))
        case .changedElsewhere:
            try FileManager.default.removeItem(at: url)
            try FileManager.default.copyItem(at: there, to: url)
        case .gone: try FileManager.default.removeItem(at: url)
        }
        switch old {
        case .ordinary, .late:
            let again = try desk.open(url)
            #expect(again.wholeText.contains("FROMBEFORE") && again.project.sections[chapter] == full.sections[chapter])
            try await again.save(to: url)
            await again.close()
            #expect(try ProjectPackage.open(url).project == again.project)
        case .changedElsewhere:
            let again = try desk.open(url)
            #expect(again.wholeText.contains("FROMTHERE") && !again.wholeText.contains("FROMBEFORE"))
            #expect(desk.unnamedText().contains("FROMBEFORE"))
        case .gone:
            let opened = try #require(try OpenedProject.openMissing(full.id, folders: desk.folders))
            #expect(ProjectSession(opened).wholeText.contains("FROMBEFORE"))
        case .unnamed: #expect(desk.unnamedText().contains("FROMBEFORE"))
        }
    }

    @Test("A record cut short by a crash is nothing unusual")
    func cutShort() async throws {
        let session = try desk.new(), id = session.project.id
        try session.type("FIRSTPAGE")
        await session.flush()
        let journal = desk.folders.journals.appending(path: "\(id)/journal"), whole = try Data(contentsOf: journal).count
        session.endRun()
        try session.type(" SECONDPAGE")
        await session.flush()
        await desk.crash(session)
        let bytes = try Data(contentsOf: journal)
        for length in [whole + 1, whole + 64, whole + 66, whole + 90, bytes.count - 1] {
            try bytes.prefix(length).write(to: journal)
            let opened = try #require(try OpenedProject.openUnnamed(id, folders: desk.folders))
            #expect(opened.waiting.isEmpty && opened.package.project.sections.values.first?.plainText == "FIRSTPAGE\n")
            desk.letGo()
        }
    }

    // MARK: Whose writing it is

    @Test("Each of two copies gets its own unsaved writing back, also when one was changed elsewhere", arguments: [false, true])
    func twoCopies(firstFirst: Bool) async throws {
        let first = try desk.save(InventedText.novel(), as: "Novel"), second = desk.file("Novel copy")
        try FileManager.default.copyItem(at: first, to: second)
        let one = try desk.open(first), two = try desk.open(second), chapter = one.chapters[0]
        try one.type(" ONLYINONE", in: chapter)
        try two.type(" ONLYINTWO", in: chapter)
        await one.flush()
        await two.flush()
        await desk.crash(one)
        var other = try ProjectPackage.open(second)
        other.project.title = "Changed elsewhere"
        try other.save()
        let opened = try (firstFirst ? [first, second] : [second, first]).map { try desk.open($0) }
        let (oneAgain, twoAgain) = firstFirst ? (opened[0], opened[1]) : (opened[1], opened[0])
        #expect(oneAgain.text(chapter).contains("ONLYINONE") && !oneAgain.text(chapter).contains("ONLYINTWO"))
        guard case .keptApart = twoAgain.recovery else { Issue.record("Not kept apart"); return }
        let apart = desk.unnamedText()
        #expect(apart.contains("ONLYINTWO") && !apart.contains("ONLYINONE"))
    }

    @Test("The writing of a copy whose file is gone is offered, and never given to the other copy as its own")
    func copyIsGone() async throws {
        let first = try desk.save(InventedText.novel(), as: "Novel"), second = desk.file("Novel copy")
        try FileManager.default.copyItem(at: first, to: second)
        let one = try desk.open(first), two = try desk.open(second)
        try two.type(" ONLYINTWO")
        await two.flush()
        await one.close()
        await desk.crash(two)
        try FileManager.default.removeItem(at: second)
        let opened = try #require(try OpenedProject.openMissing(two.project.id, folders: desk.folders))
        let missing = ProjectSession(opened)
        #expect(missing.wholeText.contains("ONLYINTWO"))
        let again = try desk.open(first)
        #expect(!again.wholeText.contains("ONLYINTWO"), "That one is somebody's already")
        await again.close()
        await missing.close()
        #expect(desk.unnamedText().contains("ONLYINTWO"))
    }

    @Test("Unsaved writing whose file is gone is found without opening anything")
    func stranded() async throws {
        let project = try InventedText.novel(), url = try desk.save(project, as: "Novel")
        let session = try desk.open(url)
        await session.flush()
        await desk.crash(session)
        let moved = desk.file("Elsewhere")
        try FileManager.default.moveItem(at: url, to: moved)
        #expect(desk.folders.strandedProjects().isEmpty, "It was only moved")
        try FileManager.default.removeItem(at: moved)
        #expect(desk.folders.strandedProjects().isEmpty, "The author deleted it, and nothing was unsaved")

        let again = try desk.save(project, as: "Novel"), writing = try desk.open(again)
        try writing.type(" ONLYHERE")
        await writing.flush()
        try FileManager.default.removeItem(at: again)
        #expect(desk.folders.strandedProjects().isEmpty, "It is open")
        await desk.crash(writing)
        let lost = desk.folders.strandedProjects()
        #expect(lost.map(\.name) == ["Novel"] && lost.map(\.id) == [project.id])
        #expect(try OpenedProject.openMissing(project.id, folders: desk.folders).map { ProjectSession($0).wholeText.contains("ONLYHERE") } == true)
        desk.letGo()
        #expect(desk.folders.strandedProjects().isEmpty && desk.unnamedText().contains("ONLYHERE"))
    }

    @Test("Writing whose file is gone and that can't be read is in the library until it can")
    func strandedAndUnreadable() async throws {
        let project = try InventedText.novel(), url = try desk.save(project, as: "Novel"), session = try desk.open(url)
        try session.type(" ONLYHERE")
        await session.flush()
        await desk.crash(session)
        try FileManager.default.removeItem(at: url)
        let journal = desk.folders.journals.appending(path: "\(project.id)/journal").path
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: journal)
        #expect(desk.folders.strandedProjects().map(\.id) == [project.id])
        #expect(throws: OpeningFailure.unreadable) { try OpenedProject.openMissing(project.id, folders: desk.folders) }
        #expect(desk.folders.unnamedProjects() == [project.id] && desk.folders.strandedProjects().isEmpty)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: journal)
        #expect(desk.unnamedText().contains("ONLYHERE"))
    }

    @Test("A journal for a file that is there, or on a drive that is away, is left alone")
    func othersJournal() async throws {
        let url = try desk.save(InventedText.novel(), as: "Novel"), session = try desk.open(url)
        try session.type(" ELSEWHERE")
        await session.flush()
        await desk.crash(session)
        let folder = desk.folders.journals.appending(path: "\(session.project.id)")
        try JournalClaims.note(URL(filePath: "/Volumes/No such drive \(UUID().uuidString)/Novel.project"), in: folder)
        let before = try Data(contentsOf: folder.appending(path: "journal"))
        #expect(try OpenedProject.openMissing(session.project.id, folders: desk.folders) == nil)
        let again = try desk.open(url)
        #expect(!again.wholeText.contains("ELSEWHERE"))
        await again.close()
        #expect(try Data(contentsOf: folder.appending(path: "journal")) == before)
    }

    @Test("A file that was moved while the app was gone gets its writing back")
    func moved() async throws {
        let url = try desk.save(InventedText.novel(), as: "Novel"), session = try desk.open(url)
        try session.type(" ALONG")
        await session.flush()
        await desk.crash(session)
        try FileManager.default.moveItem(at: url, to: desk.file("Moved"))
        let again = try desk.open(desk.file("Moved"))
        #expect(again.wholeText.contains("ALONG") && desk.journals.count == 1)
        await again.close()
    }

    @Test("Two copies that were moved, or swapped their names, while the app was gone keep their own writing", arguments: [false, true])
    func swapped(isSwapped: Bool) async throws {
        let first = try desk.save(InventedText.novel(), as: "Novel"), second = desk.file("Novel copy")
        try FileManager.default.copyItem(at: first, to: second)
        let one = try desk.open(first), two = try desk.open(second)
        try one.type(" ONLYINONE")
        try two.type(" ONLYINTWO")
        await one.flush()
        await two.flush()
        await desk.crash(one)
        try FileManager.default.moveItem(at: first, to: desk.file("Moved"))
        try FileManager.default.moveItem(at: second, to: isSwapped ? first : desk.file("Moved too"))
        if isSwapped { try FileManager.default.moveItem(at: desk.file("Moved"), to: second) }
        let two2 = try desk.open(isSwapped ? first : desk.file("Moved too")), one2 = try desk.open(isSwapped ? second : desk.file("Moved"))
        #expect(one2.wholeText.contains("ONLYINONE") && !one2.wholeText.contains("ONLYINTWO"))
        #expect(two2.wholeText.contains("ONLYINTWO") && !two2.wholeText.contains("ONLYINONE"))
        #expect(desk.folders.unnamedProjects().isEmpty)
    }

    @Test("Another running copy of the app leaves a journal alone that is in use")
    func otherApp() async throws {
        let session = try desk.new(), id = session.project.id
        try session.type("In use.")
        await session.flush()
        let folder = desk.folders.journals.appending(path: "\(id)")
        // A lock belongs to whoever opened the folder, so this one is as strange to us as another app's.
        desk.letGo()
        let handle = open(folder.path, O_RDONLY)
        #expect(flock(handle, LOCK_EX | LOCK_NB) == 0)
        #expect(throws: OpeningFailure.isOpen) { try OpenedProject.openUnnamed(id, folders: desk.folders) }
        let library = ProjectLibrary(folders: desk.folders)
        await #expect(throws: LibraryFailure.isOpen) { try await library.moveToTrash(.unnamed(id), at: nil) }
        close(handle)
        #expect(desk.unnamedText() == "In use.\n")
    }

    // MARK: No room

    @Test("A book opens with its unsaved writing when nothing can be written, and again after that")
    func noRoom() async throws {
        let url = try desk.save(InventedText.novel(), as: "Novel")
        let session = try desk.open(url)
        try session.type(" UNSAVED")
        await session.flush()
        await desk.crash(session)
        let journal = desk.folders.journals.appending(path: "\(session.project.id)")
        for _ in 0..<2 {
            try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: journal.path)
            let again = try desk.open(url)
            #expect(again.wholeText.contains("UNSAVED") && again.trouble == [.journalStopped])
            #expect(again.isSafe, "The journal from before has all of it")
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: journal.path)
            desk.letGo()
        }
        let last = try desk.open(url)
        #expect(last.wholeText.contains("UNSAVED") && last.isSafe)
        try await last.save(to: url)
        await last.close()
        #expect(desk.journals.isEmpty)
    }

    @Test("Writing that has to stand apart waits in its journal if there is no room for it")
    func noRoomApart() async throws {
        let (url, there, _) = try novelChangedElsewhere()
        let session = try desk.open(url)
        try session.type(" FROMHERE")
        await session.flush()
        await desk.crash(session)
        try FileManager.default.removeItem(at: url)
        try FileManager.default.copyItem(at: there, to: url)
        let drafts = desk.folders.drafts
        try FileManager.default.createDirectory(at: drafts, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: drafts.path)
        let opened = try OpenedProject.open(url, folders: desk.folders), again = ProjectSession(opened)
        #expect(opened.waiting == [.noRoom] && again.wholeText.contains("FROMTHERE"))
        try again.type(" More.")
        try await again.save(to: url)
        await again.close()
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: drafts.path)
        let third = try desk.open(url)
        guard case .keptApart = third.recovery else { Issue.record("Not offered again"); return }
        #expect(desk.unnamedText().contains("FROMHERE"))
        await third.close()
    }

    // MARK: Closing and going back

    @Test("A project with anything in it is not blank")
    func blank() throws {
        #expect(try desk.new().isBlank)
        func check(_ what: String, _ change: (inout Project, SectionID, inout IdentityMaker) throws -> Void) throws {
            let session = try desk.new(), id = session.firstChapter
            try session.change("Change") { project, ids in
                try change(&project, id, &ids)
                return nil
            }
            #expect(!session.isBlank, "\(what)")
        }
        try check("a chapter's note") { project, id, _ in try project.updateSection(id) { $0.note = "A page of notes" } }
        try check("a chapter's title") { project, id, _ in try project.updateSection(id) { $0.title = "One" } }
        try check("a target") { project, id, _ in try project.updateSection(id) { $0.wordTarget = 2_000 } }
        try check("the book's title") { project, _, _ in project.title = "The tide" }
        try check("a target for the day") { project, _, _ in project.dayTarget = 500 }
        try check("a second chapter") { project, _, ids in try project.addSection(role: .chapter, ids: &ids) }
        try check("a letter") { project, id, ids in try project.type("a", replacing: 0..<0, in: id, ids: &ids) }
    }

    @Test("A project the author throws away goes to the Trash with its newest words")
    func thrownAway() async throws {
        let session = try desk.new(), id = session.project.id
        try FileManager.default.createDirectory(at: desk.folders.arrival(id), withIntermediateDirectories: true)
        try session.type("Saved.")
        try await session.saveUnnamed()
        try session.type(" NEWEST")
        await session.close(discarding: true)
        #expect(desk.folders.unnamedProjects().isEmpty && desk.journals.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: desk.folders.arrival(id).path))
        #expect(desk.files(with: "NEWEST").allSatisfy { $0.contains("Thrown away") } && !desk.files(with: "NEWEST").isEmpty)
    }

    @Test("Quitting closes nothing as long as one project isn't safe, and everything can be written in afterwards")
    func refusedQuit() async throws {
        let url = try desk.save(InventedText.novel(), as: "Novel"), named = try desk.open(url), unnamed = try desk.new()
        try named.type(" INFILE")
        try unnamed.type("ONLYHERE")
        // Neither the file among the app's own nor the journal can be written.
        let journal = desk.folders.journals.appending(path: "\(unnamed.project.id)"), drafts = desk.folders.drafts
        try FileManager.default.createDirectory(at: drafts, withIntermediateDirectories: true)
        for folder in [journal, drafts] { try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path) }
        let books = [
            Departure.Book(named) { try await named.save(to: url) }, Departure.Book(unnamed) { try await unnamed.saveUnnamed() },
        ]
        #expect(await Departure.prepare(books).map(\.project.id) == [unnamed.project.id])
        #expect(await !Departure.mayClose(unnamed, isUnwanted: false))
        #expect(await Departure.mayClose(unnamed, isUnwanted: true))
        #expect(unnamed.hasUnsavedChanges && !unnamed.isSafe)
        try named.type(" AFTER")
        try unnamed.type(" AFTER")
        for folder in [journal, drafts] { try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }
        #expect(await Departure.prepare(books).isEmpty)
        #expect(throws: PackageError.readOnly) { try named.type("Too late, and the author hears it") }
        await Departure.close(books)
        #expect(desk.journals.isEmpty)
        #expect(try ProjectPackage.open(url).project == named.project)
        #expect(desk.unnamedText() == "ONLYHERE AFTER\n")
    }

    @Test("Someone who never finishes holds up neither closing nor quitting, and the words are safe before they are asked")
    func helperThatNeverReturns() async throws {
        let url = try desk.save(InventedText.novel(), as: "Novel")
        let named = try desk.open(url), unnamed = try desk.new(), unwanted = try desk.new()
        var tides = try InventedText.tides().project, ids = IdentityMaker()
        tides = tides.duplicated(ids: &ids)
        let trashed = try desk.open(try desk.save(tides, as: "Tides"))
        let helper = NSObject(), limit = Duration.milliseconds(200), all = [named, unnamed, unwanted, trashed]
        var asked = 0, late: [CheckedContinuation<Void, Never>] = []
        try named.type(" INJOURNAL")
        try unnamed.type("INDRAFT")
        try unwanted.type("INTRASH")
        try trashed.type("INJOURNALTOO")
        for session in all {
            session.closingLimit = limit
            session.beforeClosing(helper) { [desk] in
                asked += 1
                #expect(!desk.files(with: session === named ? "INJOURNAL" : session === unnamed ? "INDRAFT" : session === trashed ? "INJOURNALTOO" : "INTRASH").isEmpty)
                // Not even being cancelled makes it return.
                await withCheckedContinuation { late.append($0) }
                _ = try? desk.noteReading(session.project.id)
            }
            // The others still get their turn.
            session.beforeClosing(helper) { asked += 1 }
        }
        // Nobody has let the helpers go yet, so these only return because they don't wait for them.
        await Departure.close([Departure.Book(named) {}, Departure.Book(unnamed) {}])
        await unwanted.close(discarding: true)
        await trashed.close()
        while asked < 8 { await Task.yield() }
        #expect(late.count == 4)
        // This book has a name, and goes to the Trash from the library.
        let library = ProjectLibrary(folders: desk.folders), file = desk.file("Tides")
        try await library.moveToTrash(library.add(file), at: file)
        #expect(try desk.open(url).wholeText.contains("INJOURNAL"))
        #expect(desk.unnamedText() == "INDRAFT\n")

        // It comes back after all. What it writes about a book that was thrown away doesn't stay.
        for one in late { one.resume() }
        let reading = { [desk] (session: ProjectSession) in FileManager.default.fileExists(atPath: desk.folders.reading(session.project.id).path) }
        try await wait(for: "what was read of a book that is still there") { reading(named) && reading(unnamed) }
        try await wait(for: "the others to go") { !reading(unwanted) && !reading(trashed) }
        for _ in 0..<50 { await Task.yield() }
        #expect(reading(named) && reading(unnamed) && !reading(unwanted) && !reading(trashed))
    }

    @Test("Closing without having asked keeps a project without a name")
    func closedUnasked() async throws {
        let session = try desk.new()
        try session.type("NOBODYASKED")
        await session.close()
        #expect(desk.unnamedText().contains("NOBODYASKED"))
    }

    @Test("If it can't go to the Trash it stays")
    func cannotThrowAway() async throws {
        let folders = WorkFolders(root: desk.folders.root, fileExtension: "project", trash: .folder(URL(filePath: "/dev/null/Trash")))
        var ids = IdentityMaker()
        let session = ProjectSession(try OpenedProject.new(folders: folders, language: "en", ids: &ids))
        try session.type("STAYS")
        await session.close(discarding: true)
        #expect(desk.unnamedText().contains("STAYS"))
    }

    @Test("A letter typed while a changed file is read again stops the reload")
    func reloadRace() async throws {
        let (url, there, chapter) = try novelChangedElsewhere(), session = try desk.open(url)
        try FileManager.default.removeItem(at: url)
        try FileManager.default.copyItem(at: there, to: url)
        let fresh = try ProjectPackage.open(url)
        try session.type(" TYPEDMEANWHILE", in: chapter)
        #expect(!session.reload(fresh))
        #expect(session.text(chapter).contains("TYPEDMEANWHILE"))
        session.undo()
        #expect(session.reload(fresh) && session.text(chapter).contains("FROMTHERE"))
        await session.close()
        #expect(desk.journals.isEmpty)
    }

    @Test("Going back to a file that was changed elsewhere keeps what was here as a version")
    func goBack() async throws {
        let (url, there, _) = try novelChangedElsewhere(), session = try desk.open(url)
        try session.type(" LEFTBEHIND")
        let mine = session.project
        try FileManager.default.removeItem(at: url)
        try FileManager.default.copyItem(at: there, to: url)
        let fresh = try ProjectPackage.open(url)
        try await session.goBack(to: fresh, keeping: "Before going back")
        #expect(session.project == fresh.project && !session.hasUnsavedChanges)
        let version = try #require(await session.versions().versions.first)
        #expect(version.name == "Before going back")
        #expect(try await session.contents(of: version.version).project == mine)
        try session.type(" On.")
        try await session.save(to: url)
        await session.close()
    }

    @Test("What was only said here is there again when the author goes back to their own state")
    func answersFromHere() async throws {
        let url = try desk.save(InventedText.novel(), as: "Novel"), here = try desk.open(url), there = try desk.open(url)
        let world = here.project.worlds[0].id
        func say(_ kind: Decision.Kind, in session: ProjectSession) throws {
            try session.change("Answer") { project, ids in _ = project.addDecision(kind, names: [], in: world, ids: &ids); return nil }
        }
        try say(.sameThing, in: there)
        try await there.save(to: url)
        try say(.related, in: here)
        try say(.died, in: here)
        let mine = here.project
        try await here.goBack(to: ProjectPackage.open(url), keeping: "Mine")
        #expect(here.project == there.project)
        let version = try #require(await here.versions().versions.first { $0.version.name == "Mine" })
        try await here.restore(here.contents(of: version.version), undoName: "Back", keeping: "Theirs")
        // Both answers from here, and the one from there.
        #expect(mine.decisions.allSatisfy(here.project.decisions.contains) && there.project.decisions.allSatisfy(here.project.decisions.contains))
        await here.close()
        await there.close()
    }

    /// Everything a file has, versions as well, and the projects without a name.
    private func reach(_ url: URL) async throws -> String {
        desk.letGo()
        let session = try desk.open(url)
        var text = session.wholeText
        for version in session.package.versions().versions {
            text += try await session.contents(of: version).project.sections.values.map(\.plainText).joined()
        }
        desk.letGo()
        return text + desk.unnamedText()
    }

    enum Interruption: Equatable, CaseIterable { case writing1, writing2, writing3, writingAlways, secondSaveFails, autosave, killed, killedWriting }

    @Test("Whatever happens while the author goes back to a file, the other Mac's words stay in it", arguments: Interruption.allCases)
    func goingBackInterrupted(_ what: Interruption) async throws {
        let (url, there, _) = try novelChangedElsewhere(), session = try desk.open(url), chapter = session.chapters[0]
        try session.type(" MINE", in: chapter)
        await session.flush()
        try FileManager.default.removeItem(at: url)
        try FileManager.default.copyItem(at: there, to: url)
        let times = [.writing1: 1, .writing2: 2, .writing3: 3, .writingAlways: 9, .secondSaveFails: 1, .killedWriting: 1][what] ?? 0
        var count = 0, isStopped = false
        session.saveFile = { [unowned session] copy in
            if count == 1, what == .secondSaveFails { throw CocoaError(.fileWriteOutOfSpace) }
            if isStopped { throw CancellationError() }
            if what == .autosave {
                // One of what is open here comes in between.
                let mine = await session.snapshot(), file = session.file
                await #expect(throws: PackageError.changedOnDisk) { try await Task.detached { try file.write(mine, to: url, isNewPlace: false) }.value }
            }
            let file = session.file
            let saved = try await Task.detached { try file.write(copy, to: url, isNewPlace: false) }.value
            count += 1
            if count <= times { try session.type(" M\(count)M", in: chapter) }
            // The app is gone before the session hears of it, or right after.
            if what == .killed || what == .killedWriting { isStopped = true }
            if what == .killed { throw CancellationError() }
            session.saved(saved, isNamed: true)
        }
        var isBack = true
        do { try await session.goBack(to: ProjectPackage.open(url), keeping: "Before") } catch { isBack = false }
        #expect(isBack == [.writing1, .writing2, .autosave].contains(what))
        if !isBack { #expect(session.hasUnsavedChanges && session.text(chapter).contains("MINE")) }
        session.saveFile = nil
        await session.flush()
        if what != .killed, what != .killedWriting {
            // The next autosave, as always.
            try session.type(" LATER", in: chapter)
            if isBack {
                try await session.save(to: url)
            } else {
                await #expect(throws: PackageError.changedOnDisk) { try await session.save(to: url) }
            }
            await session.close()
        }
        let text = try await reach(url)
        let last = what == .killed || what == .killedWriting ? [] : ["LATER"]
        for word in ["MINE", "FROMTHERE"] + last + (0..<min(count, times)).map({ "M\($0 + 1)M" }) { #expect(text.contains(word), "\(word)") }
        #expect(try ProjectPackage.open(url).project.sections.values.contains { $0.plainText.contains("FROMTHERE") })
    }

    @Test("If the version can't be kept, going back changes nothing")
    func cannotGoBack() async throws {
        let url = try desk.save(InventedText.novel(), as: "Novel"), session = try desk.open(url)
        try session.type(" STAYS")
        let fresh = try ProjectPackage.open(url), mine = session.project
        try FileManager.default.removeItem(at: url)
        await #expect(throws: VersionFailure.fileIsGone) { try await session.goBack(to: fresh, keeping: "Before") }
        #expect(session.project == mine && session.hasUnsavedChanges)
    }

    @Test("Of a damaged file the journal gives back the whole project")
    func rescue() async throws {
        let url = try desk.save(InventedText.novel(), as: "Novel"), session = try desk.open(url)
        let whole = session.project
        await desk.crash(session)
        try Data("{".utf8).write(to: url.appending(path: "project.json"))
        let again = try desk.open(url)
        guard case .keptApart(let id) = again.recovery else { Issue.record("Nothing came back"); return }
        let copy = try #require(try OpenedProject.openUnnamed(id, folders: desk.folders))
        #expect(copy.package.project.sections == whole.sections && copy.package.project.outline == whole.outline)
        await again.close()
    }
}
