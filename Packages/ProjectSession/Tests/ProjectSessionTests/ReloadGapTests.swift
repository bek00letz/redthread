import Foundation
import InventedText
@testable import ProjectFile
import ProjectModel
import Testing
@testable import ProjectSession

/// Another Mac saved the book that is open here, and its files arrive one by one. A part the new file lists and can't
/// give yet stays as it is here until it arrives. A part it doesn't list was deleted there, and goes here too.
@Suite("A changed file with parts missing") @MainActor
struct ReloadGapTests {
    let desk: Desk
    init() throws { desk = try Desk() }

    enum Gap: String, CaseIterable { case missing, unreadable, empty }

    /// A book that is open here, and the same one as the other Mac saved it.
    private struct Books {
        let session: ProjectSession
        let here: URL
        let there: URL
        /// The chapter that is late, and one that isn't.
        let late: SectionID
        let other: SectionID
        /// How the late chapter was here.
        let before: String

        var file: URL { here.appending(path: path) }
        var path: String { "sections/\(late).json" }
    }

    private func books(isChangedThere: Bool = true, _ change: (inout Project, SectionID) throws -> Void = { _, _ in }) throws -> Books {
        var novel = try InventedText.novel(), ids = IdentityMaker()
        novel.addItem("Mara", ids: &ids)
        let here = try desk.save(novel, as: "Novel"), there = desk.file("There")
        try FileManager.default.copyItem(at: here, to: there)
        let session = try desk.open(here), late = session.chapters[1], other = session.chapters[0]
        let books = Books(session: session, here: here, there: there, late: late, other: other, before: session.text(late))
        try changeThere(books) { project, ids in
            try project.type("FROMTHERE ", replacing: 0..<0, in: other, ids: &ids)
            if isChangedThere { try project.type("NEWER ", replacing: 0..<0, in: late, ids: &ids) }
            try change(&project, late)
        }
        return books
    }

    private func changeThere(_ books: Books, _ change: (inout Project, inout IdentityMaker) throws -> Void) throws {
        var package = try ProjectPackage.open(books.there), ids = IdentityMaker()
        try change(&package.project, &ids)
        try package.save()
    }

    /// The other Mac's file is here, but for some parts of it.
    private func arrive(_ books: Books, without paths: [String], _ gap: Gap = .missing) throws {
        try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: books.file.path)
        try FileManager.default.removeItem(at: books.here)
        try FileManager.default.copyItem(at: books.there, to: books.here)
        for path in paths {
            let file = books.here.appending(path: path)
            switch gap {
            case .missing: try FileManager.default.removeItem(at: file)
            case .unreadable: try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
            case .empty: try Data().write(to: file)
            }
        }
    }

    /// The late chapter comes after all.
    private func arriveLate(_ books: Books, _ path: String? = nil) throws {
        let path = path ?? books.path, file = books.here.appending(path: path)
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.copyItem(at: books.there.appending(path: path), to: file)
    }

    private func reload(_ books: Books) throws { #expect(books.session.reload(try ProjectPackage.open(books.here))) }

    private var isTidy: Bool { desk.folders.unnamedProjects().isEmpty && desk.journals.isEmpty }

    // MARK: Listed and not readable

    @Test("What is open stays, and is taken from the file once it arrives", arguments: Gap.allCases, [false, true])
    func arrives(_ gap: Gap, isChangedThere: Bool) async throws {
        let books = try books(isChangedThere: isChangedThere), session = books.session
        try arrive(books, without: [books.path], gap)
        try reload(books)
        #expect(session.text(books.late) == books.before && session.text(books.other).hasPrefix("FROMTHERE"))
        #expect(!session.hasUnsavedChanges, "The author changed nothing, so nothing is asked or saved")
        #expect(session.package.notices.filter { $0.path == books.path }.map(\.kind) == [.stillOnItsWay])
        try arrive(books, without: [])
        try reload(books)
        let whole = try ProjectPackage.open(books.there)
        #expect(session.project == whole.project && session.package.notices.isEmpty)
        await session.close()
        #expect(isTidy)
    }

    @Test("It arrives while the author writes in another chapter: the save takes it in, and Undo doesn't take it out", arguments: Gap.allCases, [false, true])
    func arrivesBeforeSave(_ gap: Gap, isChangedThere: Bool) async throws {
        let books = try books(isChangedThere: isChangedThere), session = books.session
        try arrive(books, without: [books.path], gap)
        try reload(books)
        try session.type(" MINE", in: books.other)
        try arriveLate(books)
        try await session.save(to: books.here)
        let whole = try ProjectPackage.open(books.there).project
        #expect(session.project.sections[books.late] == whole.sections[books.late] && session.text(books.other).contains("MINE"))
        while session.undo() {}
        #expect(session.project == whole)
        while session.redo() {}
        await session.close()
        let saved = try ProjectPackage.open(books.here)
        #expect(saved.project.sections[books.late] == whole.sections[books.late] && saved.notices.isEmpty)
        #expect(isTidy)
    }

    @Test("Saved in between, and then it arrives", arguments: Gap.allCases, [false, true])
    func arrivesAfterSave(_ gap: Gap, isReadAgain: Bool) async throws {
        let books = try books(), session = books.session
        try arrive(books, without: [books.path], gap)
        try reload(books)
        try session.type(" MINE", in: books.other)
        try await session.save(to: books.here)
        #expect(session.text(books.late) == books.before)
        try arriveLate(books)
        if isReadAgain {
            try reload(books)
            #expect(!session.package.notices.contains { $0.kind != .setAside })
        } else {
            try session.type(" MORE", in: books.other)
            try await session.save(to: books.here)
        }
        let whole = try ProjectPackage.open(books.there).project
        #expect(session.project.sections[books.late] == whole.sections[books.late])
        #expect(try ProjectPackage.open(books.here).project == session.project)
        await session.close()
        #expect(isTidy)
    }

    private func bytes(_ file: URL) -> Data? {
        try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        return try? Data(contentsOf: file)
    }

    @Test("A save never writes the older words where newer ones are on their way, and the bar says so until they come", arguments: Gap.allCases, [false, true])
    func savedMeanwhile(_ gap: Gap, isCrash: Bool) async throws {
        let books = try books(), session = books.session
        try arrive(books, without: [books.path], gap)
        let onDisk = gap == .missing ? nil : gap == .empty ? Data() : bytes(books.there.appending(path: books.path))
        let announced = try ProjectPackage.open(books.there).filesListed[books.path]
        try reload(books)
        for word in [" MINE", " MORE"] {
            try session.type(word, in: books.other)
            try await session.save(to: books.here)
            #expect(session.text(books.late) == books.before && !session.hasUnsavedChanges)
            #expect(session.package.notices.filter { $0.path == books.path }.map(\.kind) == [.stillOnItsWay])
            #expect(try ProjectPackage.open(books.here).filesListed[books.path] == announced, "The file still says that there are newer ones")
        }
        await session.flush()
        #expect(session.isSafe)
        if isCrash { await desk.crash(session) } else { await session.close() }

        // It doesn't come for long: the words stay on the page on this Mac, however often the book is opened.
        for _ in 0..<2 {
            let again = try desk.open(books.here)
            #expect(again.text(books.late) == books.before && again.text(books.other).contains("MORE"))
            #expect(!again.hasUnsavedChanges && again.package.notices.contains { $0.path == books.path && $0.kind == .stillOnItsWay })
            await again.close()
        }
        #expect(bytes(books.file) == onDisk, "Nothing was written in its place")
        try arriveLate(books)
        let last = try desk.open(books.here)
        #expect(last.project.sections[books.late] == (try ProjectPackage.open(books.there).project.sections[books.late]))
        await last.close()
        #expect(isTidy)
    }

    @Test("If the other Mac has the same words in it, they are written: then the file is whole", arguments: Gap.allCases)
    func sameWords(_ gap: Gap) async throws {
        let books = try books(isChangedThere: false), session = books.session
        try arrive(books, without: [books.path], gap)
        try reload(books)
        try session.type(" MINE", in: books.other)
        try await session.save(to: books.here)
        #expect(!session.package.notices.contains { $0.path == books.path })
        #expect(try ProjectPackage.open(books.here).project == session.project)
        await session.close()
        #expect(isTidy)
    }

    @Test("A copy somewhere else has everything that is on the page")
    func copy() async throws {
        let books = try books(), session = books.session, place = desk.file("Copy")
        try arrive(books, without: [books.path])
        try reload(books)
        try session.type(" MINE", in: books.late)
        await #expect(throws: PackageError.changedOnDisk) { try await session.save(to: books.here) }
        _ = try session.fileForCopy().write(await session.snapshot(), to: place, isNewPlace: true)
        let copy = try ProjectPackage.open(place)
        #expect(copy.project == session.project && copy.notices.allSatisfy { $0.kind == .setAside })
        await session.close()
    }

    @Test("Someone is added while the story of the book is still on its way: it isn't written over", arguments: [false, true])
    func addedToStory(isOpen: Bool) async throws {
        let books = try books { project, _ in try project.updateItem(project.items[0].id) { $0.name = "Marah" } }
        var session = books.session
        if !isOpen { await session.close() }
        try arrive(books, without: ["story.json"])
        if isOpen { try reload(books) } else { session = try desk.open(books.here) }
        try session.change("Add") { project, ids in
            project.addItem("Tomas", ids: &ids)
            return nil
        }
        await #expect(throws: PackageError.changedOnDisk) { try await session.save(to: books.here) }
        #expect(!FileManager.default.fileExists(atPath: books.here.appending(path: "story.json").path))
        await session.flush()
        #expect(session.isSafe)
        session.undo()
        try session.type(" MINE", in: books.other)
        try await session.save(to: books.here)
        try arriveLate(books, "story.json")
        #expect(session.reload(try ProjectPackage.open(books.here)))
        #expect(session.project.items.map(\.name) == ["Marah"])
        await session.close()
    }

    @Test("The book is closed, or the app is gone, before it arrives", arguments: [false, true], [false, true])
    func openedAgain(isCrash: Bool, hasArrived: Bool) async throws {
        let books = try books()
        try arrive(books, without: [books.path])
        try reload(books)
        await books.session.flush()
        #expect(books.session.isSafe)
        if isCrash { await desk.crash(books.session) } else { await books.session.close() }
        if hasArrived { try arriveLate(books) }

        let again = try desk.open(books.here), whole = try ProjectPackage.open(books.there).project
        #expect(again.text(books.late) == (hasArrived ? whole.sections[books.late]?.plainText : books.before))
        guard case .nothing = again.recovery else { Issue.record("Nothing the author wrote was unsaved"); return }
        #expect(!again.hasUnsavedChanges)
        if !hasArrived {
            // It still gives way, however often the book was opened since.
            try again.type(" MINE", in: books.other)
            try arriveLate(books)
            try await again.save(to: books.here)
        }
        #expect(again.project.sections[books.late] == whole.sections[books.late])
        await again.close()
        #expect(isTidy)
    }

    @Test("The other Mac saves once more while the book is closed: what is still late stays, and what was deleted goes", arguments: [false, true])
    func changedAgain(isDeleted: Bool) async throws {
        let books = try books()
        try arrive(books, without: [books.path])
        try reload(books)
        await books.session.close()
        try changeThere(books) { project, ids in
            try project.type("AGAIN ", replacing: 0..<0, in: books.other, ids: &ids)
            if isDeleted { try project.deleteSection(books.late) }
        }
        try arrive(books, without: isDeleted ? [] : [books.path])
        let again = try desk.open(books.here)
        #expect(again.text(books.other).hasPrefix("AGAIN"))
        #expect(again.project.sections[books.late]?.plainText == (isDeleted ? nil : books.before))
        await again.close()
        #expect(desk.folders.unnamedProjects().isEmpty)
        #expect(desk.journals.isEmpty == isDeleted)
    }

    @Test("Written in here, it is the author's. The one that arrives then is never written over", arguments: [false, true], [false, true])
    func writtenIn(isSavedFirst: Bool, isCrash: Bool) async throws {
        let books = try books(), session = books.session
        try arrive(books, without: [books.path])
        try reload(books)
        try session.type(" MINE", in: books.late)
        if isSavedFirst {
            // The other Mac's words aren't here, so nobody can know what this would replace.
            await #expect(throws: PackageError.changedOnDisk) { try await session.save(to: books.here) }
            #expect(!FileManager.default.fileExists(atPath: books.file.path))
            try session.type(" TOO", in: books.late)
        }
        await session.flush()
        try arriveLate(books)
        if isCrash {
            await desk.crash(session)
        } else {
            await #expect(throws: PackageError.changedOnDisk) { try await session.save(to: books.here) }
            #expect(session.text(books.late).contains("MINE"))
            await session.close()
        }
        let again = try desk.open(books.here)
        #expect(again.text(books.late).hasPrefix("NEWER"))
        #expect(desk.unnamedText().contains(isSavedFirst ? "MINE TOO" : "MINE"))
        await again.close()
    }

    @Test("Notes about the story and decisions stay too", arguments: ["story.json", "decisions.json"], [false, true])
    func story(_ path: String, arrives: Bool) async throws {
        let books = try books { project, _ in try project.updateItem(project.items[0].id) { $0.name = "Marah" } }, session = books.session
        let before = session.project
        try arrive(books, without: [path])
        try reload(books)
        if path == "story.json" { #expect(session.project.items == before.items) }
        try session.type(" MINE", in: books.other)
        if arrives { try arriveLate(books, path) }
        try await session.save(to: books.here)
        let whole = try ProjectPackage.open(books.there).project
        #expect(session.project.items == (path == "story.json" && !arrives ? before.items : whole.items))
        #expect(session.project.decisions == whole.decisions)
        #expect(try ProjectPackage.open(books.here).project.sections == session.project.sections)
        if !arrives {
            try arriveLate(books, path)
            try reload(books)
        }
        #expect(try ProjectPackage.open(books.here).project == session.project && session.project.items == whole.items)
        await session.close()
        #expect(isTidy)
    }

    @Test("A scene that moved to a chapter that is here stands in both until the other arrives, and the book can be saved")
    func movedScene() async throws {
        let books = try books { project, late in
            // The other Mac moved the words to another chapter, and gave the project a world this one never had.
            guard let scene = project.sections[late]?.scenes.first, let to = project.outline.all.last(where: { $0 != late && project.sections[$0] != nil }) else { return }
            let old = project.sections[late]!, new = project.sections[to]!
            try project.setSection(ProjectSection(header: old.header, opening: old.opening, scenes: Array(old.scenes.dropFirst())))
            try project.setSection(ProjectSection(header: new.header, opening: new.opening, scenes: new.scenes + [scene]))
        }
        let session = books.session, whole = try ProjectPackage.open(books.there).project
        try arrive(books, without: [books.path])
        try reload(books)
        #expect(session.text(books.late) == books.before)
        for id in whole.outline.all where id != books.late {
            #expect(session.project.sections[id] == whole.sections[id], "What the file gives keeps its identities")
        }
        try session.type(" MINE", in: books.other)
        try await session.save(to: books.here)
        try arriveLate(books)
        try reload(books)
        #expect(session.project.sections[books.late] == whole.sections[books.late])
        await session.close()
    }

    @Test("Without its list or its order the new file says too little, so the open book stays as it is", arguments: ["manifest.json", "project.json"], Gap.allCases)
    func withoutOrder(_ path: String, _ gap: Gap) async throws {
        let books = try books(), session = books.session, before = session.project
        try arrive(books, without: [path, books.path], gap)
        #expect(!session.reload(try ProjectPackage.open(books.here)))
        #expect(session.project == before && session.isEditable)
        // And what is written now doesn't go over the file.
        try session.type(" MINE", in: books.other)
        await #expect(throws: PackageError.changedOnDisk) { try await session.save(to: books.here) }
        session.undo()
        try arrive(books, without: [])
        try reload(books)
        #expect(session.project == (try ProjectPackage.open(books.there).project))
        await session.close()
        #expect(isTidy)
    }

    @Test("Going back to a file with a part missing keeps the open one there, and all of it as a version", arguments: [false, true])
    func goingBack(arrives: Bool) async throws {
        let books = try books(), session = books.session
        try session.type(" LEFTBEHIND", in: books.other)
        let mine = session.project
        try arrive(books, without: [books.path])
        try await session.goBack(to: ProjectPackage.open(books.here), keeping: "Before going back")
        #expect(session.text(books.late) == books.before)
        #expect(session.text(books.other).hasPrefix("FROMTHERE") && !session.wholeText.contains("LEFTBEHIND"))
        let version = try #require(await session.versions().versions.first)
        #expect(try await session.contents(of: version.version).project == mine)
        if arrives { try arriveLate(books) }
        try session.type(" MINE", in: books.other)
        try await session.save(to: books.here)
        #expect(session.text(books.late).hasPrefix("NEWER") == arrives)
        await session.close()
        #expect(desk.folders.unnamedProjects().isEmpty && desk.journals.isEmpty == arrives, "What is only on this Mac stays on it")
    }

    // MARK: Listed, and still the older one

    /// The other Mac's file is here, but this part of it is still as it was: a service that replaces one file after the
    /// other leaves the older one in its place.
    private func arrive(_ books: Books, older path: String) throws {
        let older = try Data(contentsOf: books.here.appending(path: path))
        try arrive(books, without: [path])
        try older.write(to: books.here.appending(path: path))
    }

    private func says(_ session: ProjectSession, _ path: String) -> [Notice.Kind] {
        session.package.notices.filter { $0.path == path }.map(\.kind)
    }

    @Test("Saved while a chapter is still the older one: it is left as it is, the list goes on announcing the newer, and the newer takes its place", arguments: [false, true], [false, true])
    func olderLeftAlone(isReopened: Bool, isCrash: Bool) async throws {
        let books = try books(), older = try Data(contentsOf: books.file)
        try arrive(books, older: books.path)
        var session = books.session
        if isReopened {
            await session.close()
            session = try desk.open(books.here)
        } else {
            try reload(books)
        }
        let announced = try ProjectPackage.open(books.there).filesListed[books.path]
        for word in [" MINE", " MORE"] {
            #expect(session.text(books.late) == books.before && says(session, books.path) == [.notAsListed])
            try session.type(word, in: books.other)
            try await session.save(to: books.here)
            #expect(try Data(contentsOf: books.file) == older)
            #expect(try ProjectPackage.open(books.here).filesListed[books.path] == announced)
        }
        await session.flush()
        if isCrash { await desk.crash(session) } else { await session.close() }
        session = try desk.open(books.here)
        #expect(says(session, books.path) == [.notAsListed] && !session.hasUnsavedChanges)
        try session.type(" LAST", in: books.other)
        try arriveLate(books)
        try await session.save(to: books.here)
        #expect(session.text(books.late).hasPrefix("NEWER") && session.text(books.other).contains("MINE MORE LAST"))
        #expect(session.package.notices.isEmpty)
        await session.close()
        #expect(try ProjectPackage.open(books.here).notices.isEmpty)
        #expect(isTidy)
    }

    @Test("Written in the older chapter: the file isn't saved, and both stay within reach when the newer one lands on it", arguments: [false, true], [false, true])
    func olderWrittenIn(isMissing: Bool, isCrash: Bool) async throws {
        let books = try books()
        if isMissing { try arrive(books, without: [books.path]) } else { try arrive(books, older: books.path) }
        try reload(books)
        var session = books.session
        try session.type(" MINE", in: books.late)
        // Opened again it is the same as before, however often.
        for _ in 0..<3 {
            await #expect(throws: PackageError.changedOnDisk) { try await session.save(to: books.here) }
            #expect(says(session, books.path) == [isMissing ? .stillOnItsWay : .notAsListed])
            await session.flush()
            #expect(session.isSafe)
            if isCrash { await desk.crash(session) } else { await session.close(isQuitting: true) }
            session = try desk.open(books.here)
            #expect(session.text(books.late).contains("MINE") && session.hasUnsavedChanges)
        }
        await session.close()
        try arriveLate(books)
        session = try desk.open(books.here)
        #expect(session.text(books.late).hasPrefix("NEWER") && desk.unnamedText().contains("MINE"))
        try session.type(" ON", in: books.late)
        try await session.save(to: books.here)
        await session.close()
    }

    @Test("Taken back again, or saved as a copy: there is always a way on")
    func olderWayOut() async throws {
        let books = try books(), session = books.session, place = desk.file("Copy")
        try arrive(books, older: books.path)
        try reload(books)
        try session.type(" MINE", in: books.late)
        await #expect(throws: PackageError.changedOnDisk) { try await session.save(to: books.here) }
        _ = try session.fileForCopy().write(await session.snapshot(), to: place, isNewPlace: true)
        let copy = try ProjectPackage.open(place)
        #expect(copy.project == session.project && copy.notices.isEmpty)
        while session.undo() {}
        try session.type(" MINE", in: books.other)
        try await session.save(to: books.here)
        await session.close()
        #expect(isTidy)
    }

    @Test("The order, the story or the decisions are still the older ones", arguments: ["project.json", "story.json", "decisions.json"])
    func olderPart(_ path: String) async throws {
        let books = try books { project, _ in
            var ids = IdentityMaker()
            project.title = "Renamed there"
            try project.updateItem(project.items[0].id) { $0.name = "Marah" }
            let added = try project.addSection(role: .chapter, ids: &ids)
            try project.type("ADDEDTHERE", replacing: 0..<0, in: added, ids: &ids)
        }
        let session = books.session, older = try Data(contentsOf: books.here.appending(path: path))
        let isChanged = try Data(contentsOf: books.there.appending(path: path)) != older
        try arrive(books, older: path)
        try reload(books)
        #expect(says(session, path) == (isChanged ? [.notAsListed] : []))
        #expect(session.wholeText.contains("ADDEDTHERE"))
        try session.type(" MINE", in: books.other)
        try await session.save(to: books.here)
        #expect(try !isChanged || Data(contentsOf: books.here.appending(path: path)) == older)
        try session.type(" MORE", in: books.other)
        try arriveLate(books, path)
        try await session.save(to: books.here)
        let whole = try ProjectPackage.open(books.there).project
        #expect(session.project.title == whole.title && session.project.items == whole.items && session.project.outline == whole.outline)
        #expect(session.text(books.other).contains("MINE MORE") && session.package.notices.isEmpty)
        await session.close()
        #expect(try ProjectPackage.open(books.here).project == session.project)
        #expect(isTidy)
    }

    @Test("A chapter that comes before its list is never written over either, and is an ordinary one once the list is here", arguments: [false, true])
    func beforeItsList(isSaved: Bool) async throws {
        let books = try books()
        await books.session.close()
        try arriveLate(books)
        let session = try desk.open(books.here), newer = try Data(contentsOf: books.file)
        // The list is the one this Mac had read all of, so the chapter came later.
        #expect(session.text(books.late).hasPrefix("NEWER") && says(session, books.path) == [.changedOutside])
        if isSaved {
            try session.type(" MINE", in: books.other)
            try await session.save(to: books.here)
            #expect(try Data(contentsOf: books.file) == newer)
        }
        try arrive(books, without: [])
        #expect(session.reload(try ProjectPackage.open(books.here)))
        #expect(session.package.notices.isEmpty)
        try session.type(" MINE", in: books.late)
        try await session.save(to: books.here)
        await session.close()
        #expect(isTidy)
    }

    @Test("Where this Mac had read the announced one, what is there now came later: it can be written in")
    func changedSince() async throws {
        let books = try books(), session = books.session
        try arriveLate(books)
        try reload(books)
        #expect(session.text(books.late).hasPrefix("NEWER") && says(session, books.path) == [.changedOutside])
        try session.type(" MINE", in: books.late)
        try await session.save(to: books.here)
        await session.close()
        #expect(try ProjectPackage.open(books.here).notices.isEmpty)
        #expect(isTidy)
    }

    @Test("A scene moved out of a chapter that is still the older one: the chapter it went to keeps its identities")
    func movedSceneOlder() async throws {
        let books = try books { project, late in
            guard let scene = project.sections[late]?.scenes.first, let to = project.outline.all.last(where: { $0 != late && project.sections[$0] != nil }) else { return }
            let old = project.sections[late]!, new = project.sections[to]!
            try project.setSection(ProjectSection(header: old.header, opening: old.opening, scenes: Array(old.scenes.dropFirst())))
            try project.setSection(ProjectSection(header: new.header, opening: new.opening, scenes: new.scenes + [scene]))
        }
        let session = books.session, whole = try ProjectPackage.open(books.there).project
        try arrive(books, older: books.path)
        try reload(books)
        for id in whole.outline.all where id != books.late { #expect(session.project.sections[id] == whole.sections[id]) }
        try session.type(" MINE", in: books.other)
        try await session.save(to: books.here)
        try arriveLate(books)
        try reload(books)
        #expect(session.project.sections[books.late] == whole.sections[books.late])
        await session.close()
        #expect(isTidy)
    }

    // MARK: Nothing is to come

    @Test("An older chapter put back from a backup while the book is closed is an ordinary one: this Mac had read all of it", arguments: [false, true])
    func backupPutBack(isAfterCrash: Bool) async throws {
        let here = try desk.save(try InventedText.novel(), as: "Novel")
        var session = try desk.open(here)
        let late = session.chapters[1], path = "sections/\(late).json", file = here.appending(path: path)
        let backup = try Data(contentsOf: file), before = session.text(late)
        try session.type(" SINCE", in: late)
        try await session.save(to: here)
        await session.flush()
        if isAfterCrash { await desk.crash(session) } else { await session.close() }
        try backup.write(to: file)

        session = try desk.open(here)
        #expect(session.text(late) == before && says(session, path) == [.changedOutside] && !session.isHeldUp)
        try session.type(" ON", in: late)
        try await session.save(to: here)
        await session.close()
        let saved = try ProjectPackage.open(here)
        #expect(saved.notices.isEmpty && saved.project.sections[late]?.plainText.contains("ON") == true)
        #expect(desk.journals.isEmpty)
    }

    @Test("A state whose parts were not all here never counts as one this Mac has read")
    func notWhole() async throws {
        let books = try books()
        try arrive(books, older: books.path)
        try reload(books)
        try books.session.type(" MINE", in: books.other)
        try await books.session.save(to: books.here)
        await books.session.close()
        let again = try desk.open(books.here)
        #expect(says(again, books.path) == [.notAsListed])
        await again.close()
    }

    // MARK: The author doesn't want to wait

    private func keep(_ books: Books, _ session: ProjectSession) async throws {
        try await session.keepWhatIsHere(naming: "Kept")
        #expect(session.package.notices.isEmpty && session.package.awaited.isEmpty && !session.isHeldUp && !session.hasUnsavedChanges)
        let saved = try ProjectPackage.open(books.here)
        #expect(saved.project == session.project && saved.notices.isEmpty)
    }

    private func versionTexts(_ session: ProjectSession, _ id: SectionID) async throws -> [String] {
        var texts: [String] = []
        for version in try await session.versions().versions {
            texts.append(try await session.contents(of: version.version).project.sections[id]?.plainText ?? "")
        }
        return texts
    }

    @Test("Several at once are one save, and all of them can be written in", arguments: Gap.allCases, [false, true])
    func keepsSeveral(_ gap: Gap, isWrittenIn: Bool) async throws {
        let books = try books(), session = books.session
        try changeThere(books) { project, ids in try project.type("NEWER ", replacing: 0..<0, in: session.chapters[2], ids: &ids) }
        let third = session.chapters[2], older = try Data(contentsOf: books.here.appending(path: "sections/\(third).json"))
        try arrive(books, without: [books.path], gap)
        try older.write(to: books.here.appending(path: "sections/\(third).json"))
        try reload(books)
        if isWrittenIn {
            try session.type(" MINE", in: books.late)
            await #expect(throws: PackageError.changedOnDisk) { try await session.save(to: books.here) }
            #expect(session.isHeldUp)
        }
        var saves = 0
        session.saveFile = { [unowned session] copy in
            saves += 1
            session.saved(try session.file.write(copy, to: books.here, isNewPlace: false), isNamed: true)
        }
        try await session.keepWhatIsHere(naming: "Kept")
        #expect(saves == 1 && !session.hasUnsavedChanges && !session.isHeldUp)
        #expect(session.package.notices.allSatisfy { $0.kind == .setAside })
        #expect(session.text(books.late).contains("MINE") == isWrittenIn)
        try session.type(" ON", in: books.late)
        try session.type(" ON", in: third)
        try await session.save(to: books.here)
        #expect(try ProjectPackage.open(books.here).project == session.project)
        await session.close()
        #expect(isTidy)
        let again = try desk.open(books.here)
        #expect(says(again, books.path).isEmpty && again.text(third).contains("ON"))
        await again.close()
    }

    enum Moment: CaseIterable { case openAndSaved, openAndUnsaved, closed, reopened }

    @Test("The announced one comes after all: it is shown, that is said, and what the author kept is still there", arguments: Moment.allCases, [false, true])
    func comesAfterAll(_ moment: Moment, isWholeFile: Bool) async throws {
        let books = try books()
        var session = books.session
        try arrive(books, older: books.path)
        try reload(books)
        try await keep(books, session)
        try session.type(" MINE", in: books.late)
        if moment != .openAndUnsaved { try await session.save(to: books.here) }
        await session.flush()
        if moment == .closed || moment == .reopened { await session.close() }
        if moment == .reopened { session = try desk.open(books.here) }
        if isWholeFile { try arrive(books, without: []) } else { try arriveLate(books) }

        if moment == .closed {
            session = try desk.open(books.here)
        } else {
            if moment == .openAndUnsaved {
                await #expect(throws: PackageError.changedOnDisk) { try await session.save(to: books.here) }
            }
            let fresh = try ProjectPackage.open(books.here)
            #expect(session.hasToBeKept(before: fresh) && !session.reload(fresh))
            #expect(session.text(books.late).contains("MINE"), "Nothing goes from the page before it is kept")
            try await session.goBack(to: fresh, keeping: "Before the newer part")
            #expect(try await versionTexts(session, books.late).contains { $0.contains("MINE") })
        }
        #expect(session.text(books.late).hasPrefix("NEWER") && says(session, books.path).isEmpty)
        let isLostWithTheFile = moment == .closed && isWholeFile
        #expect(session.cameAfterAll?.count == 1 && session.cameAfterAll?.isVersion == !isLostWithTheFile)
        if !isLostWithTheFile { #expect(try await versionTexts(session, books.late).contains { $0.hasPrefix(books.before.trimmingCharacters(in: .newlines)) }) }
        // It is an ordinary part from here on, and said once.
        try session.type(" ON", in: books.late)
        try await session.save(to: books.here)
        await session.close()
        let again = try desk.open(books.here)
        #expect(again.cameAfterAll == nil && again.package.notices.isEmpty && again.text(books.late).contains("ON"))
        await again.close()
        #expect(isTidy)
    }

    @Test("Another copy of the book, which has the newer one, has nothing to do with it")
    func keptInOneCopy() async throws {
        let books = try books(), session = books.session
        try arrive(books, older: books.path)
        try reload(books)
        try await keep(books, session)
        await session.close()
        let other = try desk.open(books.there)
        #expect(other.cameAfterAll == nil && other.text(books.late).hasPrefix("NEWER") && other.package.notices.isEmpty)
        await other.close()
        let again = try desk.open(books.here)
        #expect(again.text(books.late) == books.before && again.package.passedOver.count == 1, "The other copy didn't make it forget")
        await again.close()
    }

    @Test("It arrives in the very moment of the press: both are there")
    func comesWithThePress() async throws {
        let books = try books(), session = books.session
        try arrive(books, older: books.path)
        try reload(books)
        try arriveLate(books)
        try await session.keepWhatIsHere(naming: "Kept")
        #expect(session.text(books.late).hasPrefix("NEWER") && session.package.awaited.isEmpty)
        #expect(try await versionTexts(session, books.late) == [books.before])
        await session.close()
        #expect(isTidy)
    }

    @Test("The app quits right after the press, or is gone: it is as before, or done, and no word is missing", arguments: [false, true], [0, 1, 2])
    func quitsAfterPress(isCrash: Bool, hops: Int) async throws {
        let books = try books(), session = books.session
        try arrive(books, older: books.path)
        try reload(books)
        try session.type(" MINE", in: books.late)
        let press = Task { try await session.keepWhatIsHere(naming: "Kept") }
        for _ in 0..<hops { await Task.yield() }
        if isCrash {
            await session.flush()
            if hops == 2 { _ = await press.result }
            await desk.crash(session)
        } else {
            let book = Departure.Book(session) { try await session.save(to: books.here) }
            #expect(await Departure.prepare([book]).isEmpty)
            await Departure.close([book])
        }
        _ = await press.result
        let again = try desk.open(books.here)
        #expect(again.text(books.late).contains("MINE") && desk.folders.unnamedProjects().isEmpty)
        if says(again, books.path).isEmpty {
            #expect(try ProjectPackage.open(books.here).notices.isEmpty)
        } else {
            #expect(says(again, books.path) == [.notAsListed] && again.hasUnsavedChanges)
            try await again.keepWhatIsHere(naming: "Kept")
        }
        try again.type(" ON", in: books.late)
        try await again.save(to: books.here)
        await again.close()
        #expect(isTidy)
    }

    @Test("The save fails: nothing has changed, it goes on waiting, and the next press works", arguments: [false, true])
    func keepingFails(isWrittenIn: Bool) async throws {
        let books = try books(), session = books.session
        try arrive(books, older: books.path)
        try reload(books)
        if isWrittenIn { try session.type(" MINE", in: books.late) }
        let onDisk = try Data(contentsOf: books.file), project = session.project
        session.saveFile = { _ in throw CocoaError(.fileWriteOutOfSpace) }
        await #expect(throws: VersionFailure.diskIsFull) { try await session.keepWhatIsHere(naming: "Kept") }
        #expect(try Data(contentsOf: books.file) == onDisk)
        #expect(session.project == project && says(session, books.path) == [.notAsListed] && session.isHeldUp == isWrittenIn)
        #expect(session.package.passedOver.isEmpty && session.memory.passedOver.isEmpty && !session.package.hasVersions)
        await session.flush()
        #expect(session.isSafe)
        session.saveFile = nil
        try await keep(books, session)
        await session.close()
        #expect(isTidy)
    }

    // MARK: Not listed

    @Test("A chapter deleted on the other Mac goes here too, also beside one that is only late", arguments: Gap.allCases, [false, true])
    func deleted(_ gap: Gap, isSavedBetween: Bool) async throws {
        let books = try books(), session = books.session, gone = session.chapters[2]
        try changeThere(books) { project, _ in try project.deleteSection(gone) }
        try arrive(books, without: [books.path], gap)
        try reload(books)
        #expect(session.project.sections[gone] == nil && !session.project.outline.all.contains(gone))
        #expect(session.text(books.late) == books.before)
        if isSavedBetween {
            try session.type(" MINE", in: books.other)
            try await session.save(to: books.here)
            let saved = try ProjectPackage.open(books.here)
            #expect(saved.project.sections[gone] == nil && saved.project.outline == session.project.outline)
            try arriveLate(books)
        } else {
            try arrive(books, without: [])
        }
        try reload(books)
        #expect(session.project.sections[gone] == nil && session.text(books.late).hasPrefix("NEWER"))
        await session.close()
        #expect(isTidy)
    }

    @Test("A late chapter that is deleted on the other Mac after all goes with the next file")
    func deletedAfterAll() async throws {
        let books = try books(), session = books.session
        try arrive(books, without: [books.path])
        try reload(books)
        await session.flush()
        try changeThere(books) { project, _ in try project.deleteSection(books.late) }
        try arrive(books, without: [])
        try reload(books)
        #expect(session.project == (try ProjectPackage.open(books.there).project))
        await session.close()
        #expect(isTidy)
    }
}
