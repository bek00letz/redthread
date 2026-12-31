import Foundation
import InventedText
import ProjectFile
@testable import ProjectModel
import Synchronization
import Testing
@testable import ProjectSession

@MainActor
@Suite("Room for pictures in an open project")
struct PictureRoomTests {
    let desk: Desk
    let url: URL
    nonisolated static let day: TimeInterval = 24 * 60 * 60

    init() throws {
        desk = try Desk()
        url = desk.file("The Salt Ferry")
        var package = try InventedText.bookWithOlderPictures()
        try package.save(to: url)
    }

    private func has(_ name: AssetName, at url: URL? = nil) -> Bool {
        FileManager.default.fileExists(atPath: (url ?? self.url).appending(path: "assets/\(name)").path)
    }

    /// Saves as if it was this many days later.
    private func save(_ session: ProjectSession, day: Double) async throws {
        let copy = await session.snapshot(), file = session.file, url = url
        let result = try await Task.detached { try file.write(copy, to: url, isNewPlace: false, now: .now + day * Self.day) }.value
        session.saved(result, isNamed: true)
    }

    private func delete(_ picture: AssetName, _ session: ProjectSession) throws {
        try session.change("Delete") { project, ids in
            try project.removePicture(picture, ids: &ids)
            return nil
        }
    }

    @Test("A deleted picture comes back with Undo, however long the project stays open")
    func undoAfterDeleting() async throws {
        let session = try desk.open(url), before = session.project
        let shown = try #require(before.pictures.first), bytes = try session.package.picture(shown)
        // No version has this one, so only Undo needs it.
        var single = ProjectPackage(project: before)
        _ = try single.addPicture(bytes, fileExtension: "png")
        try FileManager.default.removeItem(at: url)
        try single.save(to: url)
        session.reload(try ProjectPackage.open(url))
        try delete(shown, session)
        for day in stride(from: 0.0, through: 70, by: 5) { try await save(session, day: day) }
        #expect(has(shown))
        session.undo()
        #expect(session.project == before)
        #expect(try session.package.picture(shown) == bytes)
        session.redo()
        for day in stride(from: 70.0, through: 140, by: 5) { try await save(session, day: day) }
        #expect(has(shown), "Redone, and Undo can still bring it back")
        await session.close()

        // Opened again there is nothing to undo.
        let again = try desk.open(url)
        for day in stride(from: 140.0, through: 200, by: 5) { try await save(again, day: day) }
        #expect(!has(shown))
    }

    @Test("Freeing up space removes what was chosen and nothing else, and older versions stay whole")
    func freeUp() async throws {
        let session = try desk.open(url), before = session.project
        let spare = try await session.sparePictures()
        #expect(spare.map(\.versions.count) == [2, 1] && spare[0].bytes > spare[1].bytes)
        #expect(spare.map(\.versionWords) == ["Before the trip to the coast and First draft", "Before the trip to the coast"])
        try await session.removePictures([spare[0].name], fromBook: false)
        #expect(!has(spare[0].name) && has(spare[1].name) && before.pictures.allSatisfy { has($0) })
        #expect(session.project == before && !session.hasUnsavedChanges && session.undoName == nil)
        #expect(try await session.sparePictures().map(\.name) == [spare[1].name])

        // Going back works, and the place knows what happened.
        let version = try #require(try await session.versions().versions.first).version
        let old = try await session.contents(of: version)
        #expect(old.isWhole)
        try await session.restore(old, undoName: "Bring back version", keeping: "Before")
        #expect(session.project == old.project && session.project.pictures.contains(spare[0].name))
        #expect(await session.changes(since: old).isEmpty)
        try await session.save(to: url)
        let read = try ProjectPackage.open(url)
        #expect(read.notices == [] && read.isRemoved(spare[0].name))
    }

    @Test("Removing a picture of the book from all versions takes its place too, and Undo brings back only the place")
    func removeEverywhere() async throws {
        let session = try desk.open(url), before = session.project
        let shown = try #require(before.pictures.first)
        #expect(try await session.use(of: shown) == PictureUse(timesInBook: 1, versions: 2))
        try session.type("One more line.")
        let typed = session.project
        try await session.removePictures([shown], fromBook: true)
        #expect(!has(shown) && session.project.pictures.isEmpty && !session.hasUnsavedChanges)
        #expect(session.project.sections[session.firstChapter] == typed.sections[session.firstChapter])
        session.undo()
        #expect(session.project == typed)
        #expect(session.package.isRemoved(shown))
        try await session.save(to: url)
        let read = try ProjectPackage.open(url)
        #expect(read.notices == [] && read.project == typed && read.isRemoved(shown))
    }

    @Test("The same picture pasted again is a new one, also right after it was removed")
    func pastedAgain() async throws {
        let session = try desk.open(url), before = session.project
        let shown = try #require(before.pictures.first), bytes = try session.package.picture(shown)
        try await session.removePictures([shown], fromBook: true)
        try session.change("Paste", bringing: [shown: bytes]) { project, _ in
            project = before
            return nil
        }
        #expect(!session.package.isRemoved(shown))
        try await session.save(to: url)
        let read = try ProjectPackage.open(url)
        #expect(try read.picture(shown) == bytes)
        #expect(!read.isRemoved(shown))
        #expect(!String(decoding: try Data(contentsOf: url.appending(path: "manifest.json")), as: UTF8.self).contains("removedPictures"))
    }

    @Test("A picture that was never saved can be removed too, and doesn’t come back with the next save")
    func neverSaved() async throws {
        let session = try desk.open(url), before = session.project, bytes = Data("a drawing".utf8)
        let name = try #require(AssetName(data: bytes, fileExtension: "png")), shown = try #require(before.pictures.first)
        try session.change("Paste", bringing: [name: bytes]) { project, _ in
            let id = try #require(project.outline.all.last), json = String(decoding: try #require(project.sections[id]).json.data, as: UTF8.self)
            let changed = json.replacingOccurrences(of: "\(shown)", with: "\(name)")
            try project.setSection(ProjectSection(json: JSON(data: Data(changed.utf8)), place: "test"))
            return nil
        }
        #expect(session.project.pictures == [name])
        try await session.removePictures([name], fromBook: true)
        try session.type("On.")
        try await session.save(to: url)
        #expect(!has(name) && has(shown))
    }

    @Test("If the file can’t be saved, nothing changed: not the book, not Redo, not the file")
    func fails() async throws {
        let session = try desk.open(url), before = session.project
        let shown = try #require(before.pictures.first)
        // Another Mac saved meanwhile.
        var other = try ProjectPackage.open(url)
        other.project.title = "The other Mac"
        try other.save()
        await #expect(throws: VersionFailure.changedElsewhere) { try await session.removePictures([shown], fromBook: true) }
        #expect(session.project == before && session.undoName == nil && session.redoName == nil)
        #expect(has(shown))
    }

    @Test("A picture shown in a chapter whose newer one is still to come can't be removed until that is decided. The words say what to do, and nothing changed", arguments: [false, true])
    func stillToCome(isOpen: Bool) async throws {
        var session = try desk.open(url)
        let shown = try #require(session.project.pictures.first)
        let place = try #require(session.project.sections.first { $0.value.json.data.range(of: Data(shown.fingerprint.utf8)) != nil }?.key)
        let path = url.appending(path: "sections/\(place).json"), older = try Data(contentsOf: path)
        if !isOpen { await session.close() }
        // The other Mac wrote in the chapter with the picture. Its list is here, and the chapter isn't yet.
        var other = try ProjectPackage.open(url), ids = IdentityMaker()
        try other.project.type("NEWER ", replacing: 0..<0, in: place, ids: &ids)
        try other.save()
        let newer = try Data(contentsOf: path)
        try older.write(to: path)
        if isOpen { #expect(session.reload(try ProjectPackage.open(url))) } else { session = try desk.open(url) }
        try session.type("Undone. ", in: place)
        session.undo()
        let before = session.project, redo = try #require(session.redoName), list = try Data(contentsOf: url.appending(path: "manifest.json"))

        let why = VersionFailure.pictures(.heldUp)
        #expect(try await session.sparePictures().allSatisfy(\.mayBeInLatePart))
        let use = try await session.use(of: shown)
        #expect(use.mayBeInLatePart && use.question.advice.contains("If another part of the project still arrives, it shows a note in its place."))
        await #expect(throws: why) { try await session.removePictures([shown], fromBook: true) }
        #expect(session.project == before && session.redoName == redo)
        #expect(has(shown) && !session.package.isRemoved(shown))
        #expect(try Data(contentsOf: path) == older && Data(contentsOf: url.appending(path: "manifest.json")) == list)
        let words = why.words(.removingPictures(1), app: "The app")
        #expect(words.title == "The picture wasn’t removed")
        #expect(words.advice.hasPrefix("Nothing was changed. The project can’t be saved right now"))
        #expect(words.advice.contains("“Keep what is here”"))

        // It arrives, and trying again works.
        try newer.write(to: path)
        #expect(session.reload(try ProjectPackage.open(url)))
        try await session.removePictures([shown], fromBook: true)
        #expect(!has(shown) && session.text(place).contains("NEWER"))
    }

    private struct FullDisk: Error {}

    @Test("If the save fails, the picture was never out of the text, also with words typed meanwhile", arguments: [false, true])
    func failsWhileTyping(isTyping: Bool) async throws {
        let session = try desk.open(url), shown = try #require(session.project.pictures.first)
        try session.type("Undone. ")
        session.undo()
        let before = session.project, redo = try #require(session.redoName)
        var typed = before
        session.saveFile = { copy in
            #expect(!copy.project.pictures.contains(shown) && session.project == before, "The open book waits for the file")
            if isTyping {
                try session.type("Meanwhile. ")
                typed = session.project
            }
            throw FullDisk()
        }
        await #expect(throws: VersionFailure.self) { try await session.removePictures([shown], fromBook: true) }
        #expect(session.project == typed && session.project.pictures.contains(shown))
        #expect(has(shown) && !session.package.isRemoved(shown))
        if isTyping {
            #expect(session.wholeText.contains("Meanwhile."))
            session.undo()
            #expect(session.project == before, "Undo takes back the words and nothing else")
        } else {
            #expect(session.redoName == redo)
            session.redo()
            #expect(session.wholeText.contains("Undone."), "Redo still works")
        }
    }

    @Test("Words typed while the removal is saved stay, and Undo goes back through both")
    func typingMeanwhile() async throws {
        let session = try desk.open(url), shown = try #require(session.project.pictures.first), url = url
        var typed = session.project
        session.saveFile = { copy in
            try session.type("Meanwhile. ")
            typed = session.project
            session.saved(try session.file.write(copy, to: url, isNewPlace: false), isNamed: true)
        }
        try await session.removePictures([shown], fromBook: true)
        #expect(!has(shown) && session.project.pictures.isEmpty && session.wholeText.contains("Meanwhile."))
        #expect(session.hasUnsavedChanges, "Those words are not in the file yet")
        session.undo()
        #expect(session.project == typed && session.package.isRemoved(shown))
    }

    @Test("A picture in no version says when it goes")
    func whenItGoes() async throws {
        let session = try desk.open(url), shown = try #require(session.project.pictures.first)
        try await session.removePictures([shown], fromBook: true)
        let bytes = Data("a drawing".utf8), name = try #require(AssetName(data: bytes, fileExtension: "png"))
        try session.change("Paste", bringing: [name: bytes]) { project, ids in
            let section = try #require(project.sections[session.firstChapter])
            let block = TextBlock(header: BlockHeader(id: ids.make()), inlines: [.picture(Picture(id: ids.make(), asset: name))])
            try project.setSection(ProjectSection(header: section.header, opening: section.opening, scenes: section.scenes + [ProjectScene(id: ids.make(), blocks: [block])]))
            return nil
        }
        try await session.save(to: url)
        try delete(name, session)
        try await session.save(to: url)
        func words(_ session: ProjectSession) async throws -> String? {
            try await session.sparePictures().first { $0.name == name }?.versionWords
        }
        #expect(try await words(session) == "In no version. Undo can still bring it back")
        await session.close()
        let again = try desk.open(url)
        #expect(try await words(again) == "In no version, goes by itself in 30 days")
    }

    @Test("A picture that came back into the book while the list was open is refused, and stays in the text")
    func backMeanwhile() async throws {
        let session = try desk.open(url), offered = try #require(try await session.sparePictures().first).name
        let version = try #require(try await session.versions().versions.first).version, old = try await session.contents(of: version)
        try await session.restore(old, undoName: "Bring back version", keeping: "Before")
        let before = session.project
        #expect(before.pictures.contains(offered))
        await #expect(throws: VersionFailure.pictures(.isShown)) { try await session.removePictures([offered], fromBook: false) }
        #expect(session.project == before && has(offered) && !session.package.isRemoved(offered))
    }

    @Test("Unsaved writing that waits on this Mac keeps its pictures")
    func waitingJournal() async throws {
        // A copy from the Finder with writing that was never saved.
        let copy = desk.file("Copy")
        try FileManager.default.copyItem(at: url, to: copy)
        let other = try desk.open(copy)
        let version = try #require(try await other.versions().versions.last).version
        let old = try await other.contents(of: version)
        try other.change("Bring back") { project, _ in
            project = old.project
            return nil
        }
        await other.flush()
        await desk.crash(other)

        let session = try desk.open(url), spare = try await session.sparePictures()
        #expect(spare.count == 1, "The one the other writing needs is not on offer")
        let needed = try #require(old.project.pictures.subtracting(session.project.pictures).first)
        await #expect(throws: VersionFailure.pictures(.isWaitedFor)) { try await session.removePictures([needed], fromBook: true) }
        #expect(has(needed))
    }

    @Test("A crash right after a removal brings back no picture and loses no writing")
    func crash() async throws {
        let session = try desk.open(url), shown = try #require(session.project.pictures.first)
        try await session.removePictures([shown], fromBook: true)
        try session.type("Written afterwards.")
        await session.flush()
        await desk.crash(session)
        let again = try desk.open(url)
        #expect(again.wholeText.contains("Written afterwards."))
        #expect(again.project.pictures.isEmpty && again.package.notices == [])
    }

    @Test("Another Mac that has the book open goes on with the file, and what it wrote is a version")
    func twoMacs() async throws {
        let second = try Desk()
        let here = try desk.open(url), there = try second.open(url)
        try there.type("Written on the other Mac.")
        let written = there.project
        let shown = try #require(here.project.pictures.first)
        try await here.removePictures([shown], fromBook: true)
        await #expect(throws: PackageError.changedOnDisk) { try await there.save(to: url) }
        try await there.goBack(to: try ProjectPackage.open(url), keeping: "From here")
        #expect(there.project == here.project)
        let list = try await there.versions()
        #expect(list.unreadable == 0 && list.versions.count == 3)
        let kept = try await there.contents(of: try #require(list.versions.first { $0.name == "From here" }).version)
        #expect(kept.isWhole && kept.project == written)
        #expect(there.package.isRemoved(shown) && there.package.notices == [])
    }

    @Test("A project without a name can do it too")
    func unnamed() async throws {
        let session = try desk.new(), bytes = Data("a drawing".utf8)
        let name = try #require(AssetName(data: bytes, fileExtension: "png"))
        try session.type("The harbour kept two ledgers.")
        try session.change("Paste", bringing: [name: bytes]) { project, ids in
            let section = try #require(project.sections[session.firstChapter])
            let block = TextBlock(header: BlockHeader(id: ids.make()), inlines: [.picture(Picture(id: ids.make(), asset: name))])
            try project.setSection(ProjectSection(header: section.header, opening: section.opening, scenes: section.scenes + [ProjectScene(id: ids.make(), blocks: [block])]))
            return nil
        }
        _ = try await session.saveVersion(named: "One")
        try await session.removePictures([name], fromBook: true)
        #expect(session.project.pictures.isEmpty)
        #expect(!has(name, at: desk.folders.draftFile(session.project.id)))
        #expect(try await session.sparePictures().isEmpty)
    }

    @Test("Undoing a paste from a book that removed the picture leaves this book as it was, and Redo knows it again")
    func pastedFromElsewhere() async throws {
        let session = try desk.open(url), before = session.project, url = url
        func files() throws -> [String: Data] {
            try FileManager.default.subpathsOfDirectory(atPath: url.path).reduce(into: [:]) {
                $0[$1] = FileManager.default.contents(atPath: url.appending(path: $1).path)
            }
        }
        // The first save writes down since when the other pictures are unused, so it comes before.
        try await session.save(to: url)
        let was = try files(), gone = try #require(AssetName(data: Data("elsewhere".utf8), fileExtension: "png"))
        try session.change("Paste", broughtIn: true, removed: [gone]) { project, ids in
            let section = try #require(project.sections[session.firstChapter])
            let block = TextBlock(header: BlockHeader(id: ids.make()), inlines: [.picture(Picture(id: ids.make(), asset: gone))])
            try project.setSection(ProjectSection(header: section.header, opening: section.opening, scenes: section.scenes + [ProjectScene(id: ids.make(), blocks: [block])]))
            return nil
        }
        #expect(session.package.isRemoved(gone))
        try await session.save(to: url)
        #expect(try ProjectPackage.open(url).isRemoved(gone))
        session.undo()
        try await session.save(to: url)
        #expect(session.project == before)
        #expect(try files() == was)
        session.redo()
        try await session.save(to: url)
        let read = try ProjectPackage.open(url)
        #expect(read.isRemoved(gone) && read.notices == [])
    }

    @Test("In a backup the author decided about, they can free up space. What still comes then says that the picture was removed", arguments: [false, true], [false, true])
    func freeUpInBackup(comesWithItsList: Bool, isOpen: Bool) async throws {
        var other = try ProjectPackage.open(url)
        let chapter = try #require(other.project.outline.all.first { other.project.sections[$0]?.assets.isEmpty == false })
        let path = url.appending(path: "sections/\(chapter).json"), older = try Data(contentsOf: path)
        let name = try other.addPicture(Data("a drawing".utf8), fileExtension: "png")
        var ids = IdentityMaker()
        let section = try #require(other.project.sections[chapter])
        let block = TextBlock(header: BlockHeader(id: ids.make()), inlines: [.picture(Picture(id: ids.make(), asset: name))])
        try other.project.setSection(ProjectSection(header: section.header, opening: section.opening + [block], scenes: section.scenes))
        try other.save()
        let theirs = desk.file("Theirs"), files = FileManager.default
        try files.copyItem(at: url, to: theirs)
        // A tool copied the list of one save and the chapter of another.
        try older.write(to: path)
        var session = try desk.open(url)
        try await session.keepWhatIsHere(naming: "Before")
        let spare = try #require(try await session.sparePictures().first { $0.name == name })
        #expect(spare.versionWords == "In no version. It stays, because another part may still arrive")
        #expect([spare].consequence.contains("If another part of the project still arrives, it shows the same note."))
        for day in stride(from: 0.0, through: 60, by: 6) {
            try session.type(" d")
            try await save(session, day: day)
        }
        #expect(has(name), "None goes by itself")
        try await session.removePictures([name], fromBook: false)
        #expect(!has(name))
        if !isOpen {
            await session.close()
            desk.letGo()
        }

        if comesWithItsList {
            try files.removeItem(at: url)
            try files.copyItem(at: theirs, to: url)
            try files.removeItem(at: url.appending(path: "assets/\(name)"))
        } else {
            try Data(contentsOf: theirs.appending(path: "sections/\(chapter).json")).write(to: path)
        }
        if isOpen {
            try await session.goBack(to: try ProjectPackage.open(url), keeping: "Before the newer part")
        } else {
            session = try desk.open(url)
        }
        func isSaid(_ session: ProjectSession) -> Bool {
            session.project.pictures.contains(name) && session.package.isRemoved(name)
                && !session.package.notices.contains { [.missing, .damaged].contains($0.kind) }
        }
        #expect(isSaid(session), "\(session.package.notices)")
        await session.close()
        desk.letGo()
        // Also if nothing was saved in between, and after it was.
        let again = try desk.open(url)
        #expect(isSaid(again), "\(again.package.notices)")
        try again.type(" ON")
        try await again.save(to: url)
        #expect(try ProjectPackage.open(url).isRemoved(name))
    }

    private func paste(_ name: AssetName, _ data: Data, _ session: ProjectSession) throws {
        try session.change("Paste", bringing: [name: data]) { project, ids in
            let section = try #require(project.sections[session.firstChapter])
            let block = TextBlock(header: BlockHeader(id: ids.make()), inlines: [.picture(Picture(id: ids.make(), asset: name))])
            try project.setSection(ProjectSection(header: section.header, opening: section.opening + [block], scenes: section.scenes))
            return nil
        }
    }

    @Test("Undone or pasted while the removal is under way, the picture is back in the book, so none goes", arguments: [false, true])
    func backDuringRemoval(isPasted: Bool) async throws {
        let session = try desk.open(url), url = url, shown = try #require(session.project.pictures.first)
        let bytes = try session.package.picture(shown), others = try await session.sparePictures().map(\.name)
        try delete(shown, session)
        try await session.save(to: url)
        session.saveFile = { copy in
            if isPasted { try paste(shown, bytes, session) } else { session.undo() }
            let file = session.file
            session.saved(try await Task.detached { try file.write(copy, to: url, isNewPlace: false) }.value, isNamed: true)
        }
        await #expect(throws: VersionFailure.pictures(.isShown)) {
            try await session.removePictures(Set(others + [shown]), fromBook: false)
        }
        session.saveFile = nil
        #expect(session.project.pictures.contains(shown) && !session.package.isRemoved(shown))
        #expect(others.allSatisfy { has($0) } && has(shown), "None of them goes")
        try await session.save(to: url)
        let read = try ProjectPackage.open(url)
        #expect(try read.project.pictures.contains(shown) && read.picture(shown) == bytes && read.notices == [])
    }

    enum Typing: CaseIterable { case none, before, meanwhile, both }

    @Test("The app is gone between the file and the open book: no second project, and no word is missing", arguments: [false, true], Typing.allCases)
    func goneBetween(fromBook: Bool, typing: Typing) async throws {
        let session = try desk.open(url), url = url, shown = try #require(session.project.pictures.first)
        if !fromBook { try delete(shown, session) }
        try await session.save(to: url)
        if typing == .before || typing == .both { try session.type(" BEFORE", in: session.firstChapter) }
        session.saveFile = { copy in
            if typing == .meanwhile || typing == .both {
                try session.type(" MEANWHILE", in: session.firstChapter)
                await session.flush()
            }
            _ = try session.file.write(copy, to: url, isNewPlace: false)
            throw CancellationError()
        }
        try? await session.removePictures([shown], fromBook: fromBook)
        #expect(!has(shown))
        await desk.crash(session)

        let again = try desk.open(url)
        #expect(desk.folders.unnamedProjects().isEmpty)
        #expect(again.package.isRemoved(shown) && !again.project.pictures.contains(shown) && again.package.notices == [])
        #expect(again.wholeText.contains("BEFORE") == (typing == .before || typing == .both))
        #expect(again.wholeText.contains("MEANWHILE") == (typing == .meanwhile || typing == .both))
        try await again.save(to: url)
        #expect(try ProjectPackage.open(url).notices == [])
    }

    @Test("A copy made from waiting writing gets its pictures when the book's file is back, and until then the book keeps them", arguments: [false, true])
    func copyOfWaitingWriting(isInUse: Bool) async throws {
        let session = try desk.open(url), shown = try #require(session.project.pictures.first), bytes = try session.package.picture(shown)
        try session.type(" WAITING")
        await session.flush()
        await desk.crash(session)
        let away = desk.url.appending(path: "Away.project"), name = try #require(desk.journals.first)
        try FileManager.default.moveItem(at: url, to: away)
        let id = try OpenedProject.copy(name, folders: desk.folders)
        #expect(try desk.folders.missingPictures(of: id) == [shown])
        try FileManager.default.removeItem(at: desk.folders.journals.appending(path: name))
        try FileManager.default.moveItem(at: away, to: url)

        var copy = isInUse ? try #require(try OpenedProject.openUnnamed(id, folders: desk.folders)).package : nil
        let book = try desk.open(url)
        if isInUse {
            // It can't be written now, so the book has to keep the picture.
            #expect(try desk.folders.missingPictures(of: id) == [shown])
            await #expect(throws: VersionFailure.pictures(.isWaitedFor)) { try await book.removePictures([shown], fromBook: true) }
            await book.close()
            desk.letGo()
            await (try desk.open(url)).close()
            desk.letGo()
        }
        #expect(try desk.folders.missingPictures(of: id).isEmpty)
        copy = try #require(try OpenedProject.openUnnamed(id, folders: desk.folders)).package
        #expect(try copy?.picture(shown) == bytes)
        #expect(copy?.missingPictures().isEmpty == true)
    }

    @Test("Damaged writing that was set aside on this Mac may name any picture, so none goes by itself")
    func damagedJournal() async throws {
        let session = try desk.open(url), shown = try #require(session.project.pictures.first)
        let aside = desk.folders.setAside.appending(path: "\(session.project.id)-0123456789ab", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: aside, withIntermediateDirectories: true)
        try Data("cut sh".utf8).write(to: aside.appending(path: "journal"))
        let bytes = Data("a drawing".utf8), name = try #require(AssetName(data: bytes, fileExtension: "png"))
        try paste(name, bytes, session)
        try await session.save(to: url)
        try delete(name, session)
        try await session.save(to: url)
        await session.close()
        let again = try desk.open(url)
        for day in stride(from: 0.0, through: 60, by: 5) {
            try again.type(" d")
            try await save(again, day: day)
        }
        #expect(has(name) && has(shown))
        func words() async throws -> String? { try await again.sparePictures().first { $0.name == name }?.versionWords }
        #expect(try await words() == "In no version. It stays, because something damaged may have shown it")
        // Once it is gone, or whole again, nothing is in the way any more.
        let away = desk.url.appending(path: "Away")
        try FileManager.default.moveItem(at: aside, to: away)
        #expect(try await words()?.contains("goes by itself in") == true)
        try FileManager.default.moveItem(at: away, to: aside)
        var whole = try RecoveryJournal(folder: desk.url.appending(path: "Whole"))
        try whole.reset(to: ProjectPackage(project: InventedText.novel()))
        try Data(contentsOf: desk.url.appending(path: "Whole/journal")).write(to: aside.appending(path: "journal"))
        #expect(try await words()?.contains("goes by itself in") == true)
        try await again.removePictures([name], fromBook: false)
        #expect(!has(name))
    }

    @Test("A letter never reads the whole book, whatever came with it")
    func workOfALetter() throws {
        let session = try desk.open(url), reads = Mutex(0)
        try WholeBook.$onRead.withValue({ reads.withLock { $0 += 1 } }) {
            for number in 0..<20 {
                try session.type("a")
                try session.change("Typing", isWriting: true) { project, ids in
                    try project.type("b", replacing: number..<number, in: session.firstChapter, ids: &ids)
                    return nil
                }
            }
            #expect(reads.withLock { $0 } == 0)
            _ = session.project.pictures
            #expect(reads.withLock { $0 } == 1, "It is counted")
        }
    }

    @Test("What is asked and said is plain, and names the numbers")
    func words() {
        #expect(PictureUse(timesInBook: 1, versions: 0).question.advice == "No older version has it. This can’t be undone.")
        #expect(PictureUse(timesInBook: 2, versions: 3).question.advice
            == "It’s in the book 2 times, and goes from all of these places. 3 older versions have it too. They keep the caption and show a note in its place. This can’t be undone.")
        for doubt in [PictureDoubt.heldUp, .unreadable, .inConflict, .newerFormat, .isShown, .isWaitedFor, .notAsked] {
            let words = VersionFailure(doubt).words(.removingPictures(2), app: "The app")
            #expect(words.title == "The pictures weren’t removed" && words.advice.hasPrefix("Nothing was changed. "), "\(doubt)")
        }
    }
}
