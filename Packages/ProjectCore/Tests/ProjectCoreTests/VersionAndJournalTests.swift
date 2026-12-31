import Foundation
import ProjectFile
import ProjectModel
import Testing

@Suite("Versions and crash recovery")
struct VersionAndJournalTests {
    let folder: TemporaryFolder
    let file: URL
    var package: ProjectPackage
    var ids = IdentityMaker.repeatable(41)
    let date = Date(timeIntervalSince1970: 1_900_000_000)

    init() throws {
        folder = try TemporaryFolder()
        file = folder.file("Novel")
        package = ProjectPackage(project: try Samples.novella())
        try package.save(to: file)
    }

    private var first: SectionID { package.project.outline.all[0] }

    @Test("A large change is preceded by a saved version, and restoring it brings everything back")
    mutating func largeChange() throws {
        let before = package.project
        let version = try package.makeLargeChange(named: "Before renaming windows to doors", at: date, ids: &ids) { project, ids in
            let replacements = project.sections.values.flatMap { section in
                section.plainText.ranges(of: "windows").map { range in
                    Project.TextReplacement(
                        section: section.id,
                        range: range.lowerBound.utf16Offset(in: section.plainText)..<range.upperBound.utf16Offset(in: section.plainText),
                        text: "doors"
                    )
                }
            }
            try project.replaceAll(replacements, ids: &ids)
        }
        // It is on disk before anything changed.
        let onDisk = try ProjectPackage.open(file)
        #expect(onDisk.project == before)
        #expect(onDisk.versions().versions == [version])
        #expect(package.project.sections[first]?.plainText == "The house had eleven doors and ten rooms.\n")
        let changed = package.project
        try package.save()

        package = try ProjectPackage.open(file)
        #expect(package.project(in: version).project == before)
        try package.restore(version, named: "Before going back", at: date.addingTimeInterval(60), ids: &ids)
        #expect(package.project == before)
        let versions = package.versions().versions
        #expect(versions.map(\.name) == ["Before renaming windows to doors", "Before going back"])
        #expect(package.project(in: versions[1]).project == changed)
    }

    @Test("If the version cannot be saved, the change does not happen")
    mutating func refusedChange() throws {
        let before = package.project
        try Data("changed".utf8).write(to: file.appending(path: "manifest.json"))
        #expect(throws: PackageError.changedOnDisk) {
            try package.makeLargeChange(named: "Rename", at: date, ids: &ids) { project, _ in project.title = "Changed" }
        }
        #expect(package.project == before)
        #expect(package.versions().versions == [])
    }

    @Test("Versions share what did not change, and stay after many more")
    mutating func sharing() throws {
        // So that no two parts happen to be the same.
        package.project.addItem("The surveyor", foundAs: .person, in: package.project.worlds[0].id, ids: &ids)
        for number in 0..<20 {
            try package.project.type("\(number) ", replacing: 0..<0, in: first, ids: &ids)
            package.keepVersion(named: ExactString("Version \(number)"), at: date.addingTimeInterval(Double(number)), ids: &ids)
            try package.save()
        }
        let opened = try ProjectPackage.open(file)
        let versions = opened.versions().versions
        #expect(versions.count == 20)
        for (number, version) in versions.enumerated() {
            let old = opened.project(in: version)
            #expect(old.notices == [])
            #expect(old.project.sections[first]?.plainText.hasPrefix("\(number) ") == true)
        }
        let stored = try FileManager.default.contentsOfDirectory(atPath: file.appending(path: "versions/parts").path)
        // The first chapter twenty times; the other chapter, outline, story and decisions once each.
        #expect(stored.count == 24)
    }

    @Test("A damaged version is reported and does not harm the others or the project")
    mutating func damagedVersion() throws {
        let kept = package.keepVersion(named: "Kept", at: date, ids: &ids)
        let hurt = package.keepVersion(named: "Hurt", at: date, ids: &ids)
        try package.save()
        let path = file.appending(path: "versions/\(hurt.id).json")
        try Data("{".utf8).write(to: path)
        var opened = try ProjectPackage.open(file)
        #expect(opened.access == .editable)
        #expect(opened.versions().versions == [kept])
        #expect(opened.versions().notices.count == 1)
        try opened.save()
        #expect(try Data(contentsOf: path) == Data("{".utf8))
    }

    // MARK: Journal

    private var journalFolder: URL { folder.file("Journal") }

    private mutating func insertPicture(_ number: Int) throws -> AssetName {
        let name = try package.addPicture(smallPicture(number), fileExtension: "png")
        let picture = Picture(id: ids.make(), asset: name)
        try package.project.paste(
            Fragment(origin: package.project.id, lines: [.init(inlines: [.picture(picture)])]),
            replacing: 0..<0, in: first, ids: &ids
        )
        return name
    }

    @Test("Work from before a crash cannot be pushed out by new writing, and taking it back keeps it safe")
    mutating func secondCrash() throws {
        var journal = try RecoveryJournal(folder: journalFolder)
        try journal.reset(to: package)
        let gone = package.project.outline.all[1]
        try package.project.deleteSection(gone)
        let picture = try insertPicture(6)
        try journal.record(package)

        // Crash. The app opens the file and writes on without asking the author.
        let opened = try ProjectPackage.open(file)
        var second = try RecoveryJournal(folder: journalFolder)
        #expect(throws: RecoveryJournal.JournalError.holdsEarlierWork) { try second.record(opened) }

        // This time it asks, the author takes the work back, and it crashes again at once.
        guard case .unsavedChanges(let recovered) = second.recover(for: opened) else {
            Issue.record("Nothing was recovered")
            return
        }
        try second.reset(to: recovered)
        guard case .unsavedChanges(let again) = try RecoveryJournal(folder: journalFolder).recover(for: opened) else {
            Issue.record("The recovered work was gone after a second crash")
            return
        }
        #expect(again.project == package.project)
        #expect(again.project.sections[gone] == nil)
        #expect(again.project.outline[.unplaced].isEmpty)
        #expect(try again.picture(picture) == smallPicture(6))
    }

    @Test("A project that was never saved, or whose file is gone, comes back from the journal alone")
    func withoutFile() throws {
        for project in [try Samples.memoir(), try Samples.verse()] {
            let folder = self.folder.file("Journal of \(project.id)")
            var journal = try RecoveryJournal(folder: folder)
            try journal.record(ProjectPackage(project: project))
            #expect(try RecoveryJournal(folder: folder).recoverWithoutFile()?.project == project)
        }
        #expect(try RecoveryJournal(folder: folder.file("Empty")).recoverWithoutFile() == nil)
    }

    @Test("Unsaved writing comes back after a crash, pictures included")
    mutating func recovery() throws {
        var journal = try RecoveryJournal(folder: journalFolder)
        try journal.reset(to: package)
        for word in ["One ", "more ", "line. "] {
            try package.project.type(word, replacing: 0..<0, in: first, ids: &ids)
            try journal.record(package)
        }
        let name = try package.addPicture(smallPicture(8), fileExtension: "png")
        let picture = Picture(id: ids.make(), asset: name)
        try package.project.paste(
            Fragment(origin: package.project.id, lines: [.init(inlines: [.picture(picture)])]),
            replacing: 0..<0, in: first, ids: &ids
        )
        let gone = package.project.outline.all[1]
        try package.project.deleteSection(gone)
        try journal.record(package)

        // The app is gone. A new one opens the file and the journal.
        let opened = try ProjectPackage.open(file)
        guard case .unsavedChanges(var recovered) = try RecoveryJournal(folder: journalFolder).recover(for: opened) else {
            Issue.record("Nothing was recovered")
            return
        }
        #expect(recovered.project == package.project)
        #expect(recovered.project.sections[gone] == nil)
        #expect(try recovered.picture(name) == smallPicture(8))
        try recovered.save()
        #expect(try ProjectPackage.open(file).project == package.project)
        #expect(try ProjectPackage.open(file).notices == [])
    }

    @Test("A damaged journal is set aside with the pictures that exist only beside it")
    mutating func damagedWithPictures() throws {
        var journal = try RecoveryJournal(folder: journalFolder)
        try journal.reset(to: package)
        let name = try insertPicture(8)
        try journal.record(package)
        // The record that names the picture is the damaged one, so nothing else knows of it.
        let place = journalFolder.appending(path: "journal")
        var bytes = try Data(contentsOf: place)
        bytes[bytes.count - 20] ^= 0x41
        try bytes.write(to: place)

        var second = try RecoveryJournal(folder: journalFolder, setAside: folder.file("Set aside"))
        try second.reset(to: try ProjectPackage.open(file))
        let aside = try #require(second.setAside)
        #expect(try Data(contentsOf: aside.appending(path: "journal")) == bytes)
        #expect(try Data(contentsOf: aside.appending(path: "pictures/\(name)")) == smallPicture(8))
    }

    @Test("The finished file of a save that still runs is nobody's leftover")
    mutating func saveStillRunning() throws {
        let arriving = folder.file("Arriving"), id = package.project.id
        try FileManager.default.createDirectory(at: arriving, withIntermediateDirectories: true)
        // One from an earlier build, and one that another running copy of the app is saving right now.
        let old = arriving.appending(path: "\(id)"), running = arriving.appending(path: "\(id)-\(UUID().uuidString)")
        for place in [old, running] { try FileManager.default.copyItem(at: file, to: place) }
        let handle = open(running.path, O_RDONLY)
        #expect(flock(handle, LOCK_EX | LOCK_NB) == 0)
        #expect(ProjectPackage.interruptedSave(of: id, in: arriving)?.lastPathComponent == old.lastPathComponent)
        ProjectPackage.forgetInterruptedSave(of: id, in: arriving)
        #expect(try FileManager.default.contentsOfDirectory(atPath: arriving.path) == [running.lastPathComponent])
        // That app is gone. Now it is one.
        close(handle)
        #expect(ProjectPackage.interruptedSave(of: id, in: arriving)?.lastPathComponent == running.lastPathComponent)
        ProjectPackage.forgetInterruptedSave(of: id, in: arriving)
        #expect(try FileManager.default.contentsOfDirectory(atPath: arriving.path).isEmpty)
    }

    @Test("A crash between saving and clearing the journal offers nothing old")
    mutating func savedAlready() throws {
        var journal = try RecoveryJournal(folder: journalFolder)
        try journal.reset(to: package)
        try package.project.type("Saved. ", replacing: 0..<0, in: first, ids: &ids)
        try journal.record(package)
        try package.save()
        let opened = try ProjectPackage.open(file)
        guard case .nothing = try RecoveryJournal(folder: journalFolder).recover(for: opened) else {
            Issue.record("The journal offered what was already saved")
            return
        }
    }

    @Test("Writing that went on during a save comes back as this file's own, not as a conflict")
    mutating func crashAfterBackgroundSave() throws {
        var journal = try RecoveryJournal(folder: journalFolder)
        try journal.reset(to: package)
        try package.project.type("Saved. ", replacing: 0..<0, in: first, ids: &ids)
        try journal.record(package)
        // The save works on a copy while the author writes on, and the app is gone before the two meet.
        var copy = package
        try package.project.type("Later. ", replacing: 0..<0, in: first, ids: &ids)
        try journal.record(package)
        try copy.save()
        let opened = try ProjectPackage.open(file)
        #expect(opened.project != package.project)
        guard case .unsavedChanges(let recovered) = try RecoveryJournal(folder: journalFolder).recover(for: opened) else {
            Issue.record("The app's own save was taken for someone else's")
            return
        }
        #expect(recovered.project == package.project)
        #expect(recovered.savedState == opened.savedState)
    }

    @Test("A copy saved in the background hands over its file, and what was added meanwhile is still saved")
    mutating func adoptFile() throws {
        let early = try insertPicture(11)
        var copy = package
        let late = try insertPicture(12)
        package.keepVersion(named: "Late", at: date, ids: &ids)
        try copy.save()
        package.adoptFile(of: copy)
        #expect(package.savedState == copy.savedState)
        #expect(try package.picture(early) == smallPicture(11))
        #expect(try package.picture(late) == smallPicture(12))
        try package.save()
        let opened = try ProjectPackage.open(file)
        #expect(opened.project == package.project)
        #expect(opened.missingPictures() == [])
        #expect(opened.versions().versions.map(\.name) == ["Late"])
    }

    @Test("If the file changed on another Mac meanwhile, the two are not mixed")
    mutating func conflict() throws {
        let saved = try insertPicture(3)
        try package.save()
        var journal = try RecoveryJournal(folder: journalFolder)
        try journal.reset(to: package)
        var theirs = try ProjectPackage.open(file)
        try theirs.project.type("Theirs. ", replacing: 0..<0, in: first, ids: &ids)
        try theirs.project.type("Theirs. ", replacing: 0..<0, in: package.project.outline.all[1], ids: &ids)
        try theirs.save()
        try package.project.type("Mine. ", replacing: 0..<0, in: first, ids: &ids)
        let unsaved = try insertPicture(4)
        try journal.record(package)
        let opened = try ProjectPackage.open(file)
        guard case .separateCopy(var copy) = try RecoveryJournal(folder: journalFolder).recover(for: opened) else {
            Issue.record("The conflict was not noticed")
            return
        }
        // Exactly this side, with nothing of theirs, even in chapters only they changed.
        #expect(copy.project == package.project)
        #expect(try ProjectPackage.open(file).project == theirs.project)
        #expect(copy.missingPictures() == [])
        #expect(throws: PackageError.somethingElseIsThere) { try copy.save(to: file) }
        let beside = folder.file("Mine")
        try copy.save(to: beside)
        #expect(try ProjectPackage.open(beside).project == package.project)
        #expect(try ProjectPackage.open(beside).picture(saved) == smallPicture(3))
        #expect(try ProjectPackage.open(beside).picture(unsaved) == smallPicture(4))
    }

    @Test("A journal cut off anywhere still gives back every complete record")
    mutating func cutShort() throws {
        var journal = try RecoveryJournal(folder: journalFolder)
        try journal.reset(to: package)
        let url = journalFolder.appending(path: "journal")
        var states: [(length: Int, project: Project)] = [(0, package.project)]
        for word in ["é", "e\u{301}", "🦦"] {
            try package.project.type(word, replacing: 0..<0, in: first, ids: &ids)
            try journal.record(package)
            states.append((try Data(contentsOf: url).count, package.project))
        }
        let whole = try Data(contentsOf: url)
        let opened = try ProjectPackage.open(file)
        let other = folder.file("Cut")
        for length in Array(stride(from: 0, to: whole.count, by: 7)) + states.map(\.length) {
            try? FileManager.default.removeItem(at: other)
            try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
            try whole.prefix(length).write(to: other.appending(path: "journal"))
            var cut = try RecoveryJournal(folder: other)
            let expected = try #require(states.last { $0.length <= length }).project
            var found = opened.project
            if case .unsavedChanges(let recovered) = cut.recover(for: opened) { found = recovered.project }
            #expect(found == expected, "cut at \(length)")

            // Writing can go on after the cut.
            var next = opened
            next.project = expected
            next.project.title = "After"
            try cut.reset(to: next)
            guard case .unsavedChanges(let later) = try RecoveryJournal(folder: other).recover(for: opened) else {
                Issue.record("Nothing after the cut at \(length)")
                continue
            }
            #expect(later.project == next.project, "after the cut at \(length)")
        }
    }

    @Test("The journal stays small however long the author writes")
    mutating func folding() throws {
        var journal = try RecoveryJournal(folder: journalFolder)
        journal.foldingSize = 20_000
        try journal.reset(to: package)
        for number in 0..<300 {
            try package.project.type("\(number) ", replacing: 0..<0, in: first, ids: &ids)
            try journal.record(package)
        }
        let size = try Data(contentsOf: journalFolder.appending(path: "journal")).count
        #expect(size <= journal.foldingSize)
        let opened = try ProjectPackage.open(file)
        guard case .unsavedChanges(let recovered) = try RecoveryJournal(folder: journalFolder).recover(for: opened) else {
            Issue.record("Nothing was recovered")
            return
        }
        #expect(recovered.project == package.project)
    }

    @Test("Random editing through the journal comes back exactly", arguments: 0..<100 as Range<UInt64>)
    func randomJournal(_ seed: UInt64) throws {
        var session = try RandomSession(seed: 500_000 + seed)
        let file = folder.file("Random"), journalFolder = folder.file("Random journal")
        var package = ProjectPackage(project: session.project)
        try package.save(to: file)
        var journal = try RecoveryJournal(folder: journalFolder)
        try journal.reset(to: package)
        for _ in 0..<12 {
            try session.advance()
            package.project = session.project
            package.writing = session.writing
            try journal.record(package)
        }
        let opened = try ProjectPackage.open(file)
        switch try RecoveryJournal(folder: journalFolder).recover(for: opened) {
        case .unsavedChanges(let recovered):
            #expect(recovered.project == session.project, "seed \(seed)")
            #expect(recovered.writing == session.writing, "seed \(seed)")
        case .nothing: #expect(opened.project == session.project, "seed \(seed)")
        case .separateCopy: Issue.record("A conflict where there was none, seed \(seed)")
        }
    }
}
