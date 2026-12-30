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

    @Test("If the file changed on another Mac meanwhile, the two are not mixed")
    mutating func conflict() throws {
        var journal = try RecoveryJournal(folder: journalFolder)
        try journal.reset(to: package)
        var theirs = try ProjectPackage.open(file)
        try theirs.project.type("Theirs. ", replacing: 0..<0, in: first, ids: &ids)
        try theirs.save()
        try package.project.type("Mine. ", replacing: 0..<0, in: first, ids: &ids)
        try journal.record(package)
        let opened = try ProjectPackage.open(file)
        guard case .separateCopy(let copy) = try RecoveryJournal(folder: journalFolder).recover(for: opened) else {
            Issue.record("The conflict was not noticed")
            return
        }
        #expect(copy.sections[first]?.plainText.hasPrefix("Mine. ") == true)
        #expect(try ProjectPackage.open(file).project == theirs.project)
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
            try cut.record(next)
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
            try journal.record(package)
        }
        let opened = try ProjectPackage.open(file)
        switch try RecoveryJournal(folder: journalFolder).recover(for: opened) {
        case .unsavedChanges(let recovered): #expect(recovered.project == session.project, "seed \(seed)")
        case .nothing: #expect(opened.project == session.project, "seed \(seed)")
        case .separateCopy: Issue.record("A conflict where there was none, seed \(seed)")
        }
    }
}
