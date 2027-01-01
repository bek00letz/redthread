import Foundation
import InventedText
import ProjectFile
import ProjectModel
import Testing
@testable import ProjectSession

@Suite("An open project") @MainActor
struct SessionTests {
    let desk: Desk

    init() throws { desk = try Desk() }

    @Test("A new project is ready to type in, and leaves nothing behind if nothing is written")
    func new() async throws {
        let session = try desk.new()
        #expect(session.project.problems() == [])
        #expect(session.text(session.firstChapter) == "\n")
        #expect(!session.hasUnsavedChanges)
        await session.close()
        #expect(desk.journals == [])
        #expect(desk.folders.unnamedProjects() == [])
    }

    @Test("Typing is one undo until the author pauses, moves or does something else")
    func runs() throws {
        let session = try desk.new()
        for letter in ["T", "h", "e", " ", "t", "i", "d", "e"] { try session.type(letter) }
        #expect(session.history.past.count == 1)
        session.endRun()
        try session.type(".")
        #expect(session.history.past.count == 2)
        #expect(session.undo())
        #expect(session.text(session.firstChapter) == "The tide\n")
        #expect(session.undo())
        #expect(session.text(session.firstChapter) == "\n")
        #expect(!session.undo())
        #expect(session.redo() && session.redo())
        #expect(session.text(session.firstChapter) == "The tide.\n")
        #expect(!session.redo())
    }

    @Test("Undo never takes back more than about a sentence of steady typing")
    func longRuns() throws {
        let session = try desk.new()
        for word in 0..<200 { try session.type(word == 0 ? "salt" : " "); try session.type("salt") }
        let steps = session.history.past.count
        #expect(steps > 5)
        #expect(session.undo())
        #expect(session.text(session.firstChapter).count > 600)
    }

    @Test("Undo says where the change was, in whichever chapter")
    func undoPlace() throws {
        let session = try desk.open(try desk.save(InventedText.novel(), as: "Novel"))
        let chapters = session.project.outline[.body][0].children.map(\.section)
        try session.type("One.", in: chapters[0])
        try session.type("Two.", in: chapters[1])
        var seen: [ProjectSession.Place?] = []
        session.observe(desk) { change in if case .travel(let place) = change.cause { seen.append(place) } }
        session.undo()
        session.undo()
        session.redo()
        #expect(seen.map { $0?.section } == [chapters[1], chapters[0], chapters[0]])
        let end = session.text(chapters[0]).utf16.count - 1
        #expect(seen[2]?.range == end..<end)
    }

    @Test("Several changes made together are one undo")
    func together() throws {
        let session = try desk.new()
        try session.together("Drag") {
            try session.type("One. ")
            try session.type("Two. ")
        }
        #expect(session.history.past.map(\.name) == ["Drag"])
        session.undo()
        #expect(session.text(session.firstChapter) == "\n")
    }

    @Test("Dragging is a paste and a deletion. If one is refused, whichever it is, neither happened and it says so", arguments: [0, 1, 2])
    func drag(_ refused: Int) throws {
        struct Refused: Error {}
        let session = try desk.new()
        try session.type("One. ")
        let before = session.project, names = session.history.past.map(\.name)
        var seen: [Project] = []
        session.observe(desk) { _ in seen.append(session.project) }
        let isMoved = session.drag {
            // A view may keep quiet about it.
            for step in 0..<2 {
                if step == refused { _ = try? session.change("Half") { _, _ in throw Refused() } } else { try? session.type("Half. ") }
            }
            return true
        }
        #expect(isMoved == (refused == 2))
        if refused == 2 {
            #expect(session.history.past.map(\.name) == names + [ProjectSession.dragName])
            #expect(session.undo())
        } else {
            #expect(session.history.past.map(\.name) == names)
        }
        #expect(session.project == before && seen.last == before)
    }

    @Test("What is being composed is finished once, before the app looks whether everything is safe, and nothing is written after")
    func composingWhenQuitting() async throws {
        let session = try desk.new()
        var finished = 0
        session.beforeChanges(desk) {
            finished += 1
            try? session.type("last ")
        }
        let books = [Departure.Book(session) { try await session.saveUnnamed() }]
        #expect(await Departure.prepare(books).isEmpty)
        #expect(finished == 1 && session.text(session.firstChapter) == "last \n")
        #expect(throws: PackageError.readOnly) { try session.type("late") }
        #expect(!session.undo() && finished == 1)
        Departure.stay(books)
        #expect(await Departure.mayClose(session, isUnwanted: false) && finished == 2)
    }

    enum Replacing: CaseIterable { case reload, goBack, goBackWithNothingUnsaved, largeChange }

    @Test("Letters still being composed are never lost when something else takes the place of what is open", arguments: Replacing.allCases)
    func composingWhenReplaced(_ what: Replacing) async throws {
        let url = try desk.save(InventedText.novel(), as: "Novel"), session = try desk.open(url), chapter = session.firstChapter
        if what == .goBack { try session.type("MINE ", in: chapter) }
        let isLate = what == .goBack || what == .largeChange
        var isComposing = !isLate
        session.beforeChanges(desk) {
            guard isComposing else { return }
            isComposing = false
            try? session.type("COMPOSED ", in: chapter)
        }
        // They begin to compose while the version is being saved.
        session.saveFile = { [unowned session] copy in
            let file = session.file
            let saved = try await Task.detached { try file.write(copy, to: url, isNewPlace: false) }.value
            session.saved(saved, isNamed: true)
            if isLate, !session.wholeText.contains("COMPOSED") { isComposing = true }
        }
        let fresh = try ProjectPackage.open(url)
        switch what {
        case .reload: #expect(!session.reload(fresh))
        case .goBack, .goBackWithNothingUnsaved: try await session.goBack(to: fresh, keeping: "Before")
        case .largeChange:
            try await session.largeChange("Empty", keeping: "Before") { project, _ in
                try project.setSection(ProjectSection(header: SectionHeader(id: chapter, role: .chapter)))
                return nil
            }
        }
        #expect(!isComposing)
        var kept = session.wholeText
        for version in try await session.versions().versions {
            kept += try await session.contents(of: version.version).project.sections.values.map(\.plainText).joined()
        }
        #expect(kept.contains("COMPOSED"))
        session.saveFile = nil
        await session.close()
    }

    @Test("A change that fails changes nothing")
    func failure() throws {
        let session = try desk.new()
        let before = session.project
        #expect(throws: EditError.noSuchSection) {
            try session.change("Nothing") { project, ids in
                project.title = "Half done"
                try project.type("x", replacing: 0..<0, in: ids.make(), ids: &ids)
                return nil
            }
        }
        #expect(session.project == before)
        #expect(session.history.past.isEmpty)
    }
}

@Suite("Keeping what was written") @MainActor
struct SafetyTests {
    let desk: Desk

    init() throws { desk = try Desk() }

    @Test("After a crash the last writing is back, and going back to the last save is one undo")
    func crash() async throws {
        let url = try desk.save(InventedText.novel(), as: "Novel")
        let session = try desk.open(url)
        let saved = session.project
        try session.type("It was not.")
        await session.flush()
        let written = session.project
        await desk.crash(session)

        let again = try desk.open(url)
        #expect(again.project == written)
        #expect(again.hasUnsavedChanges)
        guard case .broughtBack(let old) = again.recovery else {
            Issue.record("The author was not told")
            return
        }
        #expect(old == saved)
        #expect(again.undo())
        #expect(again.project == saved)
        #expect(again.redo())
        #expect(again.project == written)
    }

    @Test("After a crash a pasted picture is back, with its file, and is stored once however often it was pasted")
    func crashWithPicture() async throws {
        let url = try desk.save(InventedText.novel(), as: "Novel")
        let session = try desk.open(url), picture = InventedText.drawing(width: 40, height: 30)
        let name = try #require(AssetName(data: picture, fileExtension: "png")), id = try #require(session.project.outline.all.first)
        let before = session.project
        for _ in 0..<2 {
            try session.change("Paste", bringing: [name: picture]) { project, ids in
                let fragment = Fragment(lines: [.init(inlines: [.picture(Picture(id: ids.make(), asset: name))])])
                try project.paste(fragment, replacing: 0..<0, in: id, ids: &ids)
                return nil
            }
        }
        #expect(session.undo() && session.undo() && session.project == before)
        #expect(session.redo() && session.redo())
        await session.flush()
        let written = session.project
        await desk.crash(session)

        let again = try desk.open(url)
        #expect(again.project == written && again.package.missingPictures().isEmpty)
        #expect(try again.package.picture(name) == picture)
        try await again.save(to: url)
        #expect(try FileManager.default.contentsOfDirectory(atPath: url.appending(path: "assets").path) == [name.description])
    }

    @Test("Writing reaches the journal by itself, within a second or two")
    func journalTiming() async throws {
        let session = try desk.new()
        let id = session.project.id
        try session.type("Nobody told it to save.")
        var found: Project?
        try await wait(for: "the journal") {
            found = try RecoveryJournal(folder: desk.folders.journals.appending(path: "\(id)")).recoverWithoutFile()?.project
            return found?.sections.isEmpty == false
        }
        #expect(found == session.project)
    }

    // MARK: While the main thread has to wait

    /// Closing a window keeps the main thread waiting until a save is done. These tests run on it, and `waitForJournal` blocks it.
    @Test("A save has its words in the journal without the main thread", .timeLimit(.minutes(1)), arguments: [false, true])
    func journalWithoutMainThread(isUnnamed: Bool) async throws {
        let session = try isUnnamed ? desk.new() : desk.open(desk.save(InventedText.novel(), as: "Novel"))
        try session.type("Before the window closes. ")
        // One that began earlier and still has to come back to the main thread.
        let earlier = Task { await session.flush() }
        await Task.yield()
        try session.type("The very last words. ")
        session.copyToSave().waitForJournal()
        let written = session.project, file = session.package.location
        session.vanish()
        await earlier.value
        await desk.crash(session)
        let again = try ProjectSession(file.map { try OpenedProject.open($0, folders: desk.folders) } ?? #require(try OpenedProject.openUnnamed(written.id, folders: desk.folders)))
        #expect(again.project == written)
    }

    @Test("An older copy never lands on a newer one in the journal")
    func olderCopyAfterNewer() async throws {
        let session = try desk.open(desk.save(InventedText.novel(), as: "Novel")), url = try #require(session.package.location)
        let keeper = JournalKeeper(try JournalClaims.fresh(session.project.id, in: desk.folders))
        let older = JournalKeeper.State(turn: 1, package: session.package, url: url)
        try session.type("Newer. ")
        let newer = JournalKeeper.State(turn: 2, package: session.package, url: url)
        try await keeper.record(newer)
        try await keeper.record(older)
        await keeper.plan(removing: [], in: older, from: older.package.project, to: older.package.project)
        #expect(await keeper.holds == newer.package.project)
    }

    @Test("A project without a name is saved without the main thread", .timeLimit(.minutes(1)))
    func unnamedWithoutMainThread() async throws {
        let session = try desk.new()
        try session.type("Not named yet.")
        let writing = try #require(session.startSavingUnnamed()), isDone = DispatchSemaphore(value: 0)
        Task.detached { _ = await writing.result; isDone.signal() }
        // Blocks the main thread, as AppKit does.
        #expect(Self.comes(isDone))
        session.savedUnnamed(try await writing.value)
        #expect(!session.hasUnsavedChanges && session.isUnnamed)
    }

    private static func comes(_ isDone: DispatchSemaphore) -> Bool { isDone.wait(timeout: .now() + 20) == .success }

    @Test("A project that never had a file comes back after a crash, before and after its first save")
    func unnamed() async throws {
        for savesFirst in [false, true] {
            let desk = try Desk()
            let session = try desk.new()
            try session.type("Untitled, and worth keeping.")
            if savesFirst { try await session.saveUnnamed() }
            try session.type(" More.")
            await session.flush()
            await desk.crash(session)
            #expect(desk.folders.unnamedProjects() == [session.project.id])
            let opened = try #require(try OpenedProject.openUnnamed(session.project.id, folders: desk.folders))
            let again = ProjectSession(opened)
            #expect(again.project == session.project)
            #expect(again.isUnnamed)
            #expect(again.hasUnsavedChanges)
            try await again.saveUnnamed()
            #expect(!again.hasUnsavedChanges)
            await again.close()
            // Quitting is not a decision to throw it away.
            #expect(desk.folders.unnamedProjects() == [session.project.id])
            #expect(desk.journals == [])
        }
    }

    @Test("Giving a project a name moves it out of the app's own files; choosing not to keep it removes it")
    func naming() async throws {
        let session = try desk.new()
        try session.type("Now it has a name.")
        try await session.saveUnnamed()
        try await session.save(to: desk.file("Named"), isNewPlace: true)
        #expect(!session.isUnnamed)
        #expect(desk.folders.unnamedProjects() == [])
        #expect(try ProjectPackage.open(desk.file("Named")).project == session.project)
        await session.close()

        let other = try desk.new()
        try other.type("Not this one.")
        try await other.saveUnnamed()
        await other.close(discarding: true)
        #expect(desk.folders.unnamedProjects() == [])
        #expect(desk.journals == [])
    }

    @Test("Writing on during a save loses nothing, and the save after it works")
    func writingDuringSave() async throws {
        let url = try desk.save(InventedText.novel(), as: "Novel")
        let session = try desk.open(url)
        for number in 0..<10 {
            try session.type(" \(number)")
            let copy = await session.snapshot(), file = session.file
            async let result = Task.detached { try file.write(copy, to: url, isNewPlace: false) }.value
            try session.type("!")
            session.saved(try await result, isNamed: true)
            #expect(session.hasUnsavedChanges)
        }
        try await session.save(to: url)
        #expect(!session.hasUnsavedChanges)
        #expect(try ProjectPackage.open(url).project == session.project)
        #expect(session.text(session.firstChapter).hasSuffix(" 0! 1! 2! 3! 4! 5! 6! 7! 8! 9!\n"))
    }

    @Test("A crash right after a background save does not look like a conflict")
    func crashAfterSave() async throws {
        let url = try desk.save(InventedText.novel(), as: "Novel")
        let session = try desk.open(url)
        try session.type(" Saved.")
        let copy = await session.snapshot()
        try session.type(" Later.")
        await session.flush()
        _ = try session.file.write(copy, to: url, isNewPlace: false)
        // Gone before the session heard that the save was done.
        await desk.crash(session)
        let again = try desk.open(url)
        #expect(again.project == session.project)
        guard case .broughtBack = again.recovery else {
            Issue.record("Its own save was taken for someone else's")
            return
        }
    }

    @Test("If the file changed elsewhere, the writing from this Mac becomes a project of its own")
    func conflict() async throws {
        let url = try desk.save(InventedText.novel(), as: "Novel")
        let session = try desk.open(url)
        try session.type(" Mine.")
        await session.flush()
        await desk.crash(session)
        var theirs = try ProjectPackage.open(url)
        theirs.project.title = "Theirs"
        try theirs.save()

        let again = try desk.open(url)
        #expect(again.project == theirs.project)
        guard case .keptApart(let id) = again.recovery else {
            Issue.record("The conflict was not noticed")
            return
        }
        #expect(desk.folders.unnamedProjects() == [id])
        let mine = ProjectSession(try #require(try OpenedProject.openUnnamed(id, folders: desk.folders)))
        #expect(mine.project.sections == session.project.sections)
        #expect(mine.project.id != again.project.id)
    }

    @Test("The same project in another working folder keeps its own journal")
    func otherFolder() async throws {
        let other = try Desk(), project = try InventedText.novel()
        let first = try desk.open(try desk.save(project, as: "Novel"))
        let second = try other.open(try other.save(project, as: "Novel"))
        try second.type(" Second.")
        await second.flush()
        #expect(desk.journals == other.journals)
        await other.crash(second)
        #expect(try other.open(other.file("Novel")).project == second.project)
        await first.close()
    }

    @Test("Two copies of one project open at once do not share a journal")
    func copies() async throws {
        let project = try InventedText.novel()
        let first = try desk.open(try desk.save(project, as: "First"))
        let second = try desk.open(try desk.save(project, as: "Second"))
        try first.type(" First.")
        try second.type(" Second.")
        await first.flush()
        await second.flush()
        #expect(desk.journals.count == 2)
        await first.close()
        await second.close()
        // Neither was saved, so both journals stay, and each goes back to its own.
        let again = try desk.open(desk.file("Second"))
        #expect(again.project == second.project)
        #expect(try desk.open(desk.file("First")).project == first.project)
        #expect(desk.journals.count == 2)
    }

    @Test("A clean close leaves no journal, and the window's memory stays")
    func cleanClose() async throws {
        let url = try desk.save(InventedText.novel(), as: "Novel")
        let session = try desk.open(url)
        try session.type(" Done.")
        let section = try #require(session.project.sections[session.firstChapter])
        session.memory.place = WritingPlace(section: section.id, caret: section.spot(at: 3), topDistance: 12)
        session.memory.folding.choose(.section(section.id), isOpen: false)
        try await session.save(to: url)
        await session.close()
        #expect(desk.journals == [])
        let again = try desk.open(url)
        #expect(again.memory == session.memory)
        #expect(again.recovery.isNothing)
    }

    @Test("If the file is gone, what this Mac still has of it comes back without a name")
    func missingFile() async throws {
        let url = try desk.save(InventedText.novel(), as: "Novel")
        let session = try desk.open(url)
        let id = session.project.id
        try session.type(" Not saved.")
        await session.flush()
        await desk.crash(session)
        try FileManager.default.removeItem(at: url)
        let again = ProjectSession(try #require(try OpenedProject.openMissing(id, folders: desk.folders)))
        #expect(again.project == session.project)
        #expect(again.isUnnamed && again.hasUnsavedChanges)
        await again.close(discarding: true)
        #expect(try OpenedProject.openMissing(id, folders: desk.folders).map { _ in true } == nil)
        #expect(desk.folders.unnamedProjects() == [])
    }

    @Test("A save stopped on its way to a drive without exchange is found again, with later writing on top")
    func stoppedOnItsWay() async throws {
        let url = try desk.save(InventedText.novel(), as: "Novel")
        let session = try desk.open(url)
        try session.type(" Saved.")
        let copy = await session.snapshot()
        var arriving = copy
        // What such a save leaves behind: a finished file in the app's own folder, and none at the address.
        try FileManager.default.createDirectory(at: desk.folders.arriving, withIntermediateDirectories: true)
        try arriving.save(to: desk.folders.arriving.appending(path: "\(copy.project.id)"))
        try session.type(" Later.")
        await session.flush()
        await desk.crash(session)
        try FileManager.default.removeItem(at: url)
        let again = ProjectSession(try #require(try OpenedProject.openMissing(copy.project.id, folders: desk.folders)))
        #expect(again.project == session.project)
        guard case .broughtBack(let saved) = again.recovery else {
            Issue.record("The later writing was not on top")
            return
        }
        #expect(saved == copy.project)
    }

    @Test("A project from a newer version can be read but not changed")
    func newer() async throws {
        let url = try desk.save(InventedText.novel(), as: "Novel")
        let manifest = url.appending(path: "manifest.json")
        let text = try String(contentsOf: manifest, encoding: .utf8)
        let newer = text.replacing(/"major"\s*:\s*1/, with: "\"major\": 9")
        #expect(newer != text)
        try Data(newer.utf8).write(to: manifest)
        let session = try desk.open(url)
        #expect(!session.isEditable)
        #expect(throws: PackageError.readOnly) { try session.type("No.") }
        await session.close()
        #expect(desk.journals == [])
    }

    @Test("When the journal cannot be written the author is told, and told again when it works")
    func journalTrouble() async throws {
        let session = try desk.new()
        try session.type("One.")
        await session.flush()
        let folder = desk.folders.journals.path
        let own = "\(folder)/\(session.project.id)/journal"
        try FileManager.default.removeItem(atPath: own)
        try FileManager.default.createDirectory(atPath: own, withIntermediateDirectories: false)
        var told = 0
        session.onTrouble { told += 1 }
        try session.type(" Two.")
        await session.flush()
        #expect(session.trouble == [.journalStopped])
        try FileManager.default.removeItem(atPath: own)
        try session.type(" Three.")
        await session.flush()
        #expect(session.trouble == [])
        #expect(told == 2)
        let kept = try RecoveryJournal(folder: URL(filePath: own).deletingLastPathComponent()).recoverWithoutFile()
        #expect(kept?.project == session.project)
    }
}

extension OpenedProject.Recovery {
    var isNothing: Bool { if case .nothing = self { true } else { false } }
}

@Suite("The list of contents") @MainActor
struct ContentsTests {
    @Test("Shows what is there, numbers chapters through parts, and lets first words stand in for titles")
    func novel() throws {
        let contents = Contents(try InventedText.novel())
        #expect(contents.zones.map(\.title) == ["Front matter", "Manuscript", "Back matter", "Not placed"])
        #expect(contents.zones[0].children.map(\.title) == ["Dedication", "Epigraph"])
        let parts = contents.zones[1].children
        #expect(parts.map(\.title) == ["Low water", "High water"])
        #expect(parts.map(\.name) == ["Part 1", "Part 2"])
        #expect(parts[0].children.map(\.title) == ["The crossing", "A letter under the chair", "Chapter 3"])
        #expect(parts[1].children.map(\.name) == ["Chapter 4", "Chapter 5"])
        let scenes = parts[0].children[0].children
        #expect(scenes.map(\.hasOwnTitle) == [false, false, true])
        #expect(scenes[0].title.hasPrefix("The Marrow was a flat-bottomed boat"))
        // One untitled scene is the chapter itself.
        #expect(parts[0].children[1].children == [])
        #expect(parts[0].children[2].children.map(\.isUnwritten) == [false, true])
    }

    @Test("Bringing it up to date gives the same as making it afresh")
    func update() throws {
        var project = try InventedText.novel()
        var contents = Contents(project), ids = IdentityMaker(InventedText.Dice(5))
        for section in project.outline.all {
            try project.type("New words. ", replacing: 0..<0, in: section, ids: &ids)
            try project.updateSection(section) { $0.title = "  Two\nlines " }
            contents.update(project)
            #expect(contents == Contents(project))
        }
        try project.deleteSection(project.outline[.body][0].section)
        contents.update(project)
        #expect(contents == Contents(project))
    }

    @Test("An empty project still shows where the manuscript goes")
    func empty() {
        var ids = IdentityMaker(InventedText.Dice(1))
        let contents = Contents(Project(id: ids.make()))
        #expect(contents.zones.map(\.title) == ["Manuscript"])
        #expect(contents.zones[0].children == [])
    }
}

@Suite("Adding") @MainActor
struct AddingTests {
    @Test("A new chapter goes after the one the author is in, inside the same part")
    func chapters() throws {
        let desk = try Desk()
        let session = try desk.open(desk.save(InventedText.novel(), as: "Novel"))
        let body = session.project.outline[.body]
        let first = body[0].children[0].section
        let new = try session.addChapter(after: first)
        #expect(session.project.outline[.body][0].children.map(\.section)[1] == new)
        #expect(Contents(session.project).name(of: new) == "Chapter 2")
        // From a part's page: its last chapter.
        let inPart = try session.addChapter(after: body[0].section)
        #expect(session.project.outline[.body][0].children.last?.section == inPart)
        // From the dedication: the end of the book, which is inside the last part.
        let atEnd = try session.addChapter(after: session.project.outline[.front][0].section)
        #expect(session.project.outline[.body].last?.children.last?.section == atEnd)
        #expect(session.undoName == "New chapter")
        for _ in 0..<3 { session.undo() }
        #expect(session.project.outline[.body] == body)
    }

    @Test("Only a project with nothing in it counts as blank")
    func blank() throws {
        let session = try Desk().new()
        #expect(session.isBlank)
        try session.type("A")
        #expect(!session.isBlank)
        session.undo()
        #expect(session.isBlank)
        try session.addChapter(after: session.firstChapter)
        #expect(!session.isBlank)
    }
}
