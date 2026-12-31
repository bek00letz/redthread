import Foundation
import InventedText
import ProjectFile
import ProjectModel
import Testing
@testable import ProjectSession

@MainActor
@Suite("Versions")
struct VersionTests {
    let desk: Desk

    init() throws { desk = try Desk() }

    private func novel() throws -> (session: ProjectSession, url: URL) {
        let url = try desk.save(try InventedText.novel(), as: "Ferry")
        return (try desk.open(url), url)
    }

    @Test("Restoring gives back exactly what was saved, and answers as going back says, as one undo, and what was there before is a version too", arguments: 0..<24)
    func restoresExactly(_ seed: UInt64) async throws {
        let (session, url) = try novel()
        var random = RandomChanges(seed, session)
        try random.make(15)
        let saved = session.project
        let version = try await session.saveVersion(named: "Kept")
        try random.make(25)
        let before = session.project

        let old = try await session.contents(of: version)
        #expect(old.isWhole && old.project == saved, "seed \(seed)")
        #expect(session.project == before, "Reading a version changed the project")
        #expect(await session.changes(since: old).isEmpty == (saved == before))

        let kept = try #require(try await session.restore(old, undoName: "Restore", keeping: "Before"))
        var expected = before
        expected.goBack(to: saved)
        #expect(session.project == expected, "seed \(seed)")
        #expect(session.project.decisions == expected.decisions && session.project.withoutDecisions == saved.withoutDecisions, "seed \(seed)")
        #expect(try await session.contents(of: kept).project == before, "seed \(seed)")
        #expect(await session.changes(since: old).isEmpty)
        #expect(try await session.restore(old, undoName: "Restore", keeping: "Before") == nil, "Nothing to restore makes no version")
        session.undo()
        #expect(session.project == before, "seed \(seed)")
        session.redo()

        // All of it is in the file, for another Mac as well.
        try await session.save(to: url)
        let onDisk = try ProjectPackage.open(url)
        #expect(onDisk.project == expected)
        #expect(onDisk.versions().versions.map(\.name).sorted { $0.string < $1.string } == ["Before", "Kept"])
        #expect(onDisk.versions().notices == [])
    }

    @Test("An answer given since stays, and then nothing is left to bring back")
    func answersStay() async throws {
        let (session, _) = try novel(), world = session.project.worlds[0].id
        let block = try #require(session.project.sections.values.flatMap(\.blocks).first { $0.plainText.utf16.count > 5 })
        let version = try await session.saveVersion(named: "Kept"), old = try await session.contents(of: version)
        try session.change("Answer") { project, ids in
            project.addDecision(.misread, passages: [project.passage(in: block.id, 0..<5)!], ids: &ids)
            return nil
        }
        // Nothing would come back, so there is nothing to offer.
        #expect(await session.changes(since: old).isEmpty)
        try session.change("Title") { project, _ in project.title = "Another"; return nil }
        #expect(await session.changes(since: old).project == [.title])
        let answered = session.project.decisions
        #expect(try await session.restore(old, undoName: "Restore", keeping: "Before") != nil)
        #expect(session.project.decisions == answered && session.project.title == old.project.title)
        #expect(await session.changes(since: old).isEmpty)
        #expect(try await session.restore(old, undoName: "Restore", keeping: "Before") == nil)
        // One about words the version doesn't have would go, so that counts.
        try session.change("Answer") { project, ids in
            project.addDecision(.isA, answer: "person", names: ["Nobody in this book"], in: world, ids: &ids)
            return nil
        }
        #expect(await session.changes(since: old).project == [.story])
        #expect(try await session.restore(old, undoName: "Restore", keeping: "Before") != nil)
        #expect(session.project.decisions == answered)
        #expect(await session.changes(since: old).isEmpty)
    }

    @Test("One section comes back, also when it was deleted since, and the others stay as they are", arguments: 0..<12)
    func restoresOneSection(_ seed: UInt64) async throws {
        let (session, _) = try novel()
        let version = try await session.saveVersion(named: "Kept")
        let old = try await session.contents(of: version)
        var random = RandomChanges(seed + 100, session)
        try random.make(30)
        for id in old.project.outline.all {
            let before = session.project
            let kept = try await session.restore(id, from: old, undoName: "Restore chapter", keeping: "Before")
            #expect(session.project.sections[id]?.plainText == old.project.sections[id]?.plainText, "seed \(seed)")
            func labels(_ project: Project) -> [ExactString?] {
                [Subject(form: .section, uuid: id.uuid)].map { project.label(of: $0)?.name }
            }
            if before.labels == old.project.labels { #expect(labels(session.project) == labels(old.project), "seed \(seed)") }
            #expect(session.project.sections[id]?.header.wordTarget == old.project.sections[id]?.header.wordTarget)
            #expect(session.project.sections.filter { $0.key != id } == before.sections.filter { $0.key != id }, "seed \(seed)")
            #expect(session.project.problems() == [])
            guard let kept else {
                #expect(session.project == before)
                continue
            }
            #expect(try await session.contents(of: kept).project == before)
            session.undo()
            #expect(session.project == before)
        }
        let made = try session.addChapter(after: nil)
        let later = try await session.saveVersion(named: "Later")
        #expect(try await session.contents(of: later).project.sections[made] != nil)
        await #expect(throws: VersionFailure.noSuchSection) {
            try await session.restore(made, from: old, undoName: "Restore", keeping: "Before")
        }
    }

    @Test("Going back leaves the writing history alone, and versions do not hold it")
    func history() async throws {
        let novel = try InventedText.novel(), url = desk.file("Ferry"), day = try #require(CalendarDay("2031-04-02"))
        var package = ProjectPackage(project: novel), ids = IdentityMaker()
        let chapter = novel.outline[.body][0].children[0].section
        try package.project.type("Four words were written. ", replacing: 0..<0, in: chapter, ids: &ids)
        package.writing.count(WrittenWords(from: novel, to: package.project, on: day))
        let writing = package.writing
        #expect(writing.words(on: day).added == 4)
        try package.save(to: url)

        let session = try desk.open(url)
        let old = try await session.contents(of: try await session.saveVersion(named: "Kept"))
        try session.type("Later.", in: chapter)
        try await session.restore(chapter, from: old, undoName: "Restore", keeping: "Before")
        try session.type("Later.", in: chapter)
        try await session.restore(old, undoName: "Restore", keeping: "Before")
        #expect(session.project == old.project && session.package.writing == writing)
        session.undo()
        #expect(session.package.writing == writing)
        try await session.save(to: url)
        #expect(try ProjectPackage.open(url).writing == writing)
        await session.close()
    }

    @Test("A project without a name keeps its versions, and takes them along when it gets one")
    func unnamed() async throws {
        let session = try desk.new()
        try session.type("The first line.")
        let version = try await session.saveVersion(named: "First")
        #expect(session.isUnnamed)
        #expect(try ProjectPackage.open(desk.folders.draftFile(session.project.id)).versions().versions == [version])
        try session.type(" And a second.")
        try await session.save(to: desk.file("Named"), isNewPlace: true)
        #expect(try ProjectPackage.open(desk.file("Named")).versions().versions == [version])
        #expect(try await session.contents(of: version).project.sections[session.firstChapter]?.plainText == "The first line.\n")
    }

    @Test("If the version cannot be saved nothing changes, and the reason is clear")
    func refused() async throws {
        let (session, url) = try novel()
        try session.type("Unsaved.")
        let before = session.project
        func refuses(_ failure: VersionFailure) async {
            await #expect(throws: failure) {
                try await session.largeChange("Rename", keeping: "Before") { project, _ in
                    project.title = "Changed"
                    return nil
                }
            }
            #expect(session.project == before)
        }
        // Another Mac saved it.
        var other = try ProjectPackage.open(url)
        other.project.title = "Theirs"
        try other.save()
        await refuses(.changedElsewhere)
        #expect(try ProjectPackage.open(url).project == other.project)

        let elsewhere = desk.file("Moved")
        try FileManager.default.moveItem(at: url, to: elsewhere)
        await refuses(.fileIsGone)
        await #expect(throws: VersionFailure.fileIsGone) { try await session.versions() }
        session.saveFile = { _ in throw CocoaError(.fileWriteOutOfSpace) }
        await refuses(.diskIsFull)
        session.saveFile = { _ in throw CocoaError(.fileWriteNoPermission) }
        await refuses(.notAllowed)
        // The document says it saved, but the version is not there.
        session.saveFile = { _ in }
        await #expect(throws: VersionFailure.self) { try await session.saveVersion(named: "Kept") }
        #expect(session.project == before)
    }

    @Test("A file that was moved while open keeps its versions within reach")
    func moved() async throws {
        let (session, url) = try novel()
        let version = try await session.saveVersion(named: "Kept")
        try FileManager.default.moveItem(at: url, to: desk.file("Elsewhere"))
        session.fileMoved(to: desk.file("Elsewhere"))
        #expect(try await session.versions().versions.map(\.version) == [version])
        try await session.saveVersion(named: "Second")
        #expect(try ProjectPackage.open(desk.file("Elsewhere")).versions().versions.count == 2)
    }

    enum Command: CaseIterable { case large, everyWord, wholeVersion, oneChapter, arranged }

    private static func chapter(_ project: Project) -> SectionID { project.outline.sections(in: .body)[0] }

    private func write(_ words: String, _ session: ProjectSession) throws {
        try session.change("Write") { project, ids in
            try project.type(words, replacing: 0..<0, in: Self.chapter(project), ids: &ids)
            return nil
        }
    }

    /// Everything that saves a version first, asked for in a task of its own.
    private func ask(_ command: Command, _ session: ProjectSession, _ old: VersionContents) async throws {
        switch command {
        case .large:
            try await session.largeChange("Rename", keeping: "Before") { project, _ in
                project.title = "Changed"
                return nil
            }
        case .everyWord:
            let search = BookSearch(session)
            search.open(.project, at: nil, isReplacing: true)
            search.look(for: FindQuery("the"))
            search.replace(with: "that")
            try await wait(for: "the plan") { search.plan.map { $0.count > 0 } ?? false }
            try await search.replaceAll(undoName: { "Replace \($0)" }, keeping: "Before")
        case .wholeVersion: try await session.restore(old, undoName: "Restore", keeping: "Before")
        case .oneChapter: try await session.restore(Self.chapter(old.project), from: old, undoName: "Restore", keeping: "Before")
        case .arranged:
            var arranged = session.project
            arranged.title = "Arranged"
            try await session.adopt(arranged, insteadOf: session.project, name: "Arrange", keeping: "Before")
        }
    }

    @Test("Whoever takes it back before the version is in the file gets no change and no version", arguments: Command.allCases, [true, false])
    func takenBack(_ command: Command, isNamed: Bool) async throws {
        let session = isNamed ? try novel().session : try desk.new()
        try write("Over the water to the mill. ", session)
        let old = try await session.contents(of: try await session.saveVersion(named: "Kept"))
        try write("More of the ferry. ", session)
        let before = session.project, undo = session.undoName, place = try #require(session.package.location), file = session.file
        var task: Task<Void, any Error>?, saves = 0
        if isNamed {
            session.saveFile = { copy in
                saves += 1
                task?.cancel()
                session.saved(try file.write(copy, to: place, isNewPlace: false), isNamed: true)
            }
        }
        let there = try ProjectPackage.open(place)
        task = Task { try await ask(command, session, old) }
        // A project without a name has nobody in between, so it is taken back at once.
        if !isNamed { task?.cancel() }
        await #expect(throws: (any Error).self) { try await task?.value }
        #expect(session.project == before && session.undoName == undo && saves == (isNamed ? 1 : 0))
        let now = try ProjectPackage.open(place)
        #expect(now.savedState == there.savedState && now.versions().versions.map(\.name.string) == ["Kept"])

        // It can be asked for again, and what was written meanwhile is still there to be saved.
        session.saveFile = nil
        task = Task { try await ask(command, session, old) }
        try await task?.value
        #expect(session.project != before && session.package.versions().versions.map(\.name.string).sorted() == ["Before", "Kept"])
        session.undo()
        #expect(session.project == before)
    }

    @Test("Taken back once the version is there, nothing changes either, and once it is changed it stays so")
    func takenBackLate() async throws {
        let (session, url) = try novel(), before = session.project, file = session.file
        var task: Task<ProjectVersion, any Error>?
        session.saveFile = { copy in
            session.saved(try file.write(copy, to: url, isNewPlace: false), isNamed: true)
            task?.cancel()
        }
        task = Task {
            try await session.largeChange("Rename", keeping: "Before") { project, _ in
                project.title = "Changed"
                return nil
            }
        }
        await #expect(throws: VersionFailure.cancelled) { try await task?.value }
        #expect(session.project == before && session.undoName == nil)

        session.saveFile = nil
        task = Task {
            try await session.largeChange("Rename", keeping: "Before") { project, _ in
                project.title = "Changed"
                task?.cancel()
                return nil
            }
        }
        _ = try await task?.value
        #expect(session.project.title == "Changed" && session.undoName == "Rename")
    }

    @Test("Words written while the version is being saved are in a version before anything changes")
    func writingOn() async throws {
        let (session, url) = try novel()
        var saves = 0, isWriting = true
        let file = session.file
        session.saveFile = { copy in
            saves += 1
            if isWriting { try session.type("More \(saves). ") }
            if saves == 2 { isWriting = false }
            session.saved(try file.write(copy, to: url, isNewPlace: false), isNamed: true)
        }
        var seen: Project?
        let kept = try await session.largeChange("Rename", keeping: "Before") { project, _ in
            seen = project
            project.title = "Changed"
            return nil
        }
        #expect(saves == 3)
        #expect(try await session.contents(of: kept).project == seen)

        isWriting = true
        saves = 10
        await #expect(throws: VersionFailure.keptChanging) {
            try await session.largeChange("Rename", keeping: "Before") { project, _ in
                project.title = "Never"
                return nil
            }
        }
        #expect(session.project.title == "Changed")
    }

    @Test("Stopped at any point of a restore, the project is either as it was or as it should be, never between")
    func stopped() async throws {
        for step in 0..<3 {
            let url = try desk.save(try InventedText.novel(), as: "Stopped \(step)")
            var session = try desk.open(url)
            let old = try await session.contents(of: try await session.saveVersion(named: "Kept"))
            try session.type("Later writing.")
            let before = session.project
            switch step {
            case 0:
                // The version is in the file, and the app is gone before anything else, even the journal, knows.
                _ = await session.snapshot()
                var copy = session.package, ids = IdentityMaker()
                copy.keepVersion(named: "Before", reason: .beforeRestore, at: .now, ids: &ids)
                _ = try session.file.write(copy, to: url, isNewPlace: false)
            case 1: _ = try await session.saveVersion(named: "Before", reason: .beforeRestore)
            default: _ = try await session.restore(old, undoName: "Restore", keeping: "Before")
            }
            await desk.crash(session)
            session = try desk.open(url)
            #expect(session.project == (step == 2 ? old.project : before), "step \(step)")
            let versions = try await session.versions().versions
            #expect(versions.count == 2)
            let last = try #require(versions.first { $0.reason == .beforeRestore })
            #expect(try await session.contents(of: last.version).project == before, "step \(step)")
            await session.close()
        }
    }

    @Test("A damaged version is never restored whole, and what can be read of it still comes back")
    func damaged() async throws {
        let (session, url) = try novel()
        let version = try await session.saveVersion(named: "Kept")
        let chapters = session.project.outline[.body][0].children.map(\.section)
        for id in chapters { try session.type("Newer.", in: id) }
        try await session.save(to: url)
        // One stored chapter is damaged by the drive.
        let parts = url.appending(path: "versions/parts")
        let hurt = try #require(try FileManager.default.contentsOfDirectory(atPath: parts.path).first {
            try String(contentsOf: parts.appending(path: $0), encoding: .utf8).contains("work the letter free")
        })
        try Data("{".utf8).write(to: parts.appending(path: hurt))

        let before = session.project, old = try await session.contents(of: version)
        #expect(!old.isWhole)
        #expect(old.damaged == [chapters[1]])
        #expect(try await session.versions().versions.map(\.words) == [nil])
        await #expect(throws: VersionFailure.damaged([chapters[1]])) {
            try await session.restore(old, undoName: "Restore", keeping: "Before")
        }
        await #expect(throws: VersionFailure.noSuchSection) {
            try await session.restore(chapters[1], from: old, undoName: "Restore", keeping: "Before")
        }
        #expect(session.project == before)
        #expect(await session.changes(since: old).sections.first { $0.id == chapters[1] }?.changes == [.unreadable])
        try await session.restore(chapters[0], from: old, undoName: "Restore", keeping: "Before")
        #expect(session.text(chapters[0]) == old.project.sections[chapters[0]]?.plainText)
    }

    @Test("A project from a newer version of the app can be read, and gets no version")
    func newer() async throws {
        let url = try desk.save(try InventedText.novel(), as: "Newer")
        let manifest = url.appending(path: "manifest.json")
        let text = try String(contentsOf: manifest, encoding: .utf8).replacingOccurrences(of: "\"major\": 1", with: "\"major\": 9")
        try Data(text.utf8).write(to: manifest)
        let session = try desk.open(url)
        #expect(!session.isEditable)
        await #expect(throws: VersionFailure.readOnly) { try await session.saveVersion(named: "Kept") }
        #expect(try String(contentsOf: manifest, encoding: .utf8) == text)
        #expect(try await session.versions().versions == [])
    }

    @Test("A full drive refuses the change, and with room again it works", .enabled(if: SmallDrive.isAllowed))
    func fullDrive() async throws {
        let drive = try SmallDrive(in: desk.url)
        let url = drive.url.appending(path: "Ferry.project", directoryHint: .isDirectory)
        var package = ProjectPackage(project: try InventedText.novel())
        try package.save(to: url)
        let session = try desk.open(url), before = session.project
        try drive.fill()
        await #expect(throws: VersionFailure.diskIsFull) { try await session.saveVersion(named: "Kept") }
        #expect(session.project == before)
        #expect(try ProjectPackage.open(url).project == before)
        try drive.makeRoom()
        let version = try await session.saveVersion(named: "Kept")
        try drive.disconnect()
        await #expect(throws: VersionFailure.driveIsAway) { try await session.saveVersion(named: "Second") }
        await #expect(throws: VersionFailure.driveIsAway) { try await session.versions() }
        try drive.connect()
        #expect(try await session.versions().versions.map(\.version) == [version])
        await session.close()
    }

    @Test("How much room versions take, and what they do to saving")
    func room() async throws {
        func size(_ path: String, in url: URL) -> Int {
            let folder = url.appending(path: path)
            return ((try? FileManager.default.subpathsOfDirectory(atPath: folder.path)) ?? []).reduce(0) { sum, name in
                let values = try? folder.appending(path: name).resourceValues(forKeys: [.fileSizeKey])
                return sum + (values?.fileSize ?? 0)
            }
        }
        let url = try desk.save(try InventedText.long(chapters: 40, wordsPerChapter: 2_500), as: "Long")
        let session = try desk.open(url), chapters = session.project.outline.all, clock = ContinuousClock()
        let words = session.project.wordCount, book = size("sections", in: url)
        try session.type("One.")
        let first = try await clock.measure { try await session.save(to: url) }
        for day in 0..<40 {
            try session.type("A sentence more for today.", in: chapters[day % chapters.count])
            try await session.saveVersion(named: "Day \(day)")
        }
        let daily = size("versions", in: url)
        try await session.largeChange("Rename", keeping: "Before") { project, ids in
            for id in chapters { try project.type("Marrow ", replacing: 0..<0, in: id, ids: &ids) }
            return nil
        }
        try await session.saveVersion(named: "After the rename")
        let renamed = size("versions", in: url)
        try session.type("Two.")
        let last = try await clock.measure { try await session.save(to: url) }
        var count = 0
        let list = try await clock.measure { count = try await session.versions().versions.count }
        #expect(count == 42)
        print("""
        ROOM: \(words) words in 40 chapters are \(book / 1024) KB.
        ROOM: 40 versions, one chapter changed for each: \(daily / 1024) KB, \((daily - book) / 40 / 1024) KB for each after the first.
        ROOM: a change to every chapter adds \((renamed - daily) / 1024) KB.
        ROOM: a save took \(first) without versions and \(last) with 42. Listing them took \(list).
        """)
        // Only what changed is stored again.
        #expect(daily < book * 3)
    }
}

@Suite("Differences")
struct DifferenceTests {
    @Test("Each kind of change is called what it is")
    func kinds() throws {
        let old = try InventedText.novel()
        var new = old, ids = IdentityMaker(InventedText.Dice(9))
        #expect(ProjectDifference(from: old, to: new).isEmpty)
        let low = old.outline[.body][0], chapters = low.children.map(\.section), bells = old.outline[.body][1].children[0].section
        try new.type("Later, ", replacing: 0..<0, in: chapters[0], ids: &ids)
        try new.updateSection(chapters[0]) { $0.title = "The other crossing" }
        try new.moveSection(chapters[2], to: .body, inside: low.section, at: 0)
        try new.deleteSection(chapters[1])
        try new.updateSection(bells) { $0.note = "Which door?" }
        try new.setLabel(new.labels[0].id, of: Subject(form: .section, uuid: bells.uuid))
        new.dayTarget = 300
        new.pages = PagePlan(kind: .book, size: nil)
        let added = try new.addSection(role: .chapter, title: "New", ids: &ids)
        new.author = "Nobody"
        let difference = ProjectDifference(from: old, to: new)
        #expect(difference.project == [.author, .targets, .pages])
        var changes = Dictionary(uniqueKeysWithValues: difference.sections.map { ($0.id, $0.changes) })
        // Two that changed places: one of them moved, and either will do.
        #expect(changes.values.filter { $0.contains(.moved) }.count == 1)
        changes = changes.mapValues { $0.subtracting([.moved]) }.filter { !$0.value.isEmpty }
        #expect(changes == [
            chapters[0]: [.text, .renamed], chapters[1]: [.removed], bells: [.notes, .label], added: [.added],
        ])
        let removed = try #require(difference.sections.first { $0.id == chapters[1] })
        #expect(removed.before == .init(name: "Chapter 2", title: "A letter under the chair", full: "Chapter 2 · A letter under the chair") && removed.after == nil)
        var only = old
        only.extras["later"] = "something"
        #expect(ProjectDifference(from: old, to: only).project == [.other])
    }

    @MainActor
    @Test("Passage by passage, both texts can be put together again, and equal text is never called different", arguments: 0..<30)
    func passages(_ seed: UInt64) throws {
        let desk = try Desk(), session = try desk.open(try desk.save(try InventedText.novel(), as: "Ferry"))
        let old = session.project
        var random = RandomChanges(seed + 500, session)
        try random.make(30)
        func text(_ section: ProjectSection?) -> [String] {
            guard let section else { return [] }
            return section.opening.map(\.plainText) + section.scenes.flatMap { ["*"] + $0.blocks.map(\.plainText) }
        }
        func words(_ passage: TextDifference.Passage) -> String {
            switch passage { case .sceneBreak: "*"; case .paragraph(let block): block.plainText }
        }
        for id in Set(old.outline.all + session.project.outline.all) {
            let before = old.sections[id], after = session.project.sections[id]
            let difference = TextDifference(from: before, to: after), pieces = difference.pieces
            #expect(text(before) == pieces.compactMap { piece in
                switch piece { case .same(let one), .removed(let one), .changed(let one, _): words(one); case .added: nil }
            }, "seed \(seed)")
            #expect(text(after) == pieces.compactMap { piece in
                switch piece { case .same(let one), .added(let one), .changed(_, let one): words(one); case .removed: nil }
            }, "seed \(seed)")
            if before == after { #expect(difference.isEmpty) }
        }
        var ids = IdentityMaker(InventedText.Dice(seed + 1_000)), copied = old
        let copy = try copied.duplicateSection(old.outline.all[3], ids: &ids)
        #expect(TextDifference(from: old.sections[old.outline.all[3]], to: copied.sections[copy]).isEmpty)
    }

    @Test("Words are counted the way people count them", arguments: [
        ("", 0), ("One", 1), ("  two  words ", 2), ("don’t sea-wall", 2), ("wait — what—now", 3), ("“Go,” she said.", 3),
        ("— * —", 0), ("In 1887, 3.5 miles", 4), ("東京の夜", 3), ("Ильза ушла", 2), ("line\u{2028}break", 2),
    ])
    func counting(_ text: String, _ count: Int) {
        let section = ProjectSection(
            header: SectionHeader(id: SectionID(UUID()), role: .chapter), opening: [TextBlock(id: BlockID(UUID()), text: ExactString(text))]
        )
        #expect(section.wordCount == count, "\(text)")
    }

    @Test("The length of a book is its manuscript, and a long one is counted quickly")
    func length() throws {
        let novel = try InventedText.novel(), clock = ContinuousClock()
        func words(_ zone: OutlineZone) -> Int {
            func all(_ nodes: [OutlineNode]) -> [SectionID] { nodes.flatMap { [$0.section] + all($0.children) } }
            return all(novel.outline[zone]).reduce(0) { $0 + (novel.sections[$1]?.wordCount ?? 0) }
        }
        #expect(novel.wordCount == words(.body) && words(.front) > 0 && words(.unplaced) > 0)
        let long = try InventedText.long(chapters: 40, wordsPerChapter: 2_500)
        var count = 0
        let time = clock.measure { count = long.wordCount }
        print("WORDS: \(count) words counted in \(time)")
        #expect(count > 100_000 && time < .seconds(5))
    }
}

extension Project {
    fileprivate var withoutDecisions: Project {
        var result = self
        for decision in decisions { result.removeDecision(decision.id) }
        return result
    }
}
