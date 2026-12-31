import Foundation
import ProjectFile
import ProjectModel
import Testing

@Suite("Files from older and newer programs")
struct FormatChangeTests {
    /// What the code of each older version wrote itself, 1.0 from `Samples.novel` and 1.1 from `Samples.marked`.
    /// They must never be written again.
    static func oldFile(_ minor: Int) -> URL {
        URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/format-1.\(minor)", directoryHint: .isDirectory)
    }

    private func sample(_ minor: Int) throws -> Project { try minor == 0 ? Samples.novel() : Samples.marked() }

    let folder: TemporaryFolder
    let file: URL

    init() throws {
        folder = try TemporaryFolder()
        file = folder.file("Novel")
    }

    private func contents(_ url: URL) throws -> [String: Data] {
        try FileManager.default.subpathsOfDirectory(atPath: url.path).reduce(into: [:]) { found, path in
            found[path] = FileManager.default.contents(atPath: url.appending(path: path).path)
        }
    }

    @Test("An older file opens as what it is, and opening changes nothing", arguments: [0, 1])
    func opensOldFile(_ minor: Int) throws {
        try FileManager.default.copyItem(at: Self.oldFile(minor), to: file)
        let before = try contents(file)
        let opened = try ProjectPackage.open(file), again = try ProjectPackage.open(file)
        #expect(opened.format == FormatVersion(major: 1, minor: minor))
        // The sample's picture was never a real file.
        #expect(opened.access == .editable && opened.notices.map(\.kind) == [.missing])
        let sample = try sample(minor)
        #expect(opened.project == sample)
        #expect(opened.project.labels.map(\.name) == (minor == 0 ? ["Needs work", "Done"] : ["Needs work", "Check the tide", "Done"]))
        #expect(opened.project.wordTarget == (minor == 0 ? nil : 90_000) && opened.writing.isEmpty == (minor == 0))
        // The app compares what is open with what was opened, so the two have to be the same every time.
        #expect(again.project == opened.project)
        var journal = try RecoveryJournal(folder: folder.file("Journal"))
        try journal.reset(to: opened)
        guard case .nothing = try RecoveryJournal(folder: folder.file("Journal")).recover(for: again) else {
            Issue.record("An untouched old file seemed to have unsaved changes")
            return
        }
        #expect(try contents(file) == before)
    }

    @Test("An older file is edited and saved as the newest version without losing anything", arguments: [0, 1])
    func savesOldFile(_ minor: Int) throws {
        try FileManager.default.copyItem(at: Self.oldFile(minor), to: file)
        var package = try ProjectPackage.open(file)
        let old = package.project
        package.project.title = "Changed"
        try package.save()
        var read = try ProjectPackage.open(file)
        #expect(read.format == FormatVersion(major: 1, minor: 2), "There is no pinboard in it, so nothing needs a newer one")
        #expect(read.notices.map(\.kind) == [.missing])
        read.project.title = old.title
        #expect(read.project == old)
        // Files the new fields do not concern are written just as the older version wrote them.
        let was = try contents(Self.oldFile(minor)), now = try contents(file)
        #expect(Set(was.keys) == Set(now.keys))
        for path in was.keys where path != "manifest.json" && path != "project.json" { #expect(was[path] == now[path], "\(path)") }
    }

    @Test("Everything new survives the file, and saving again writes the same bytes")
    func newFile() throws {
        var package = ProjectPackage(project: try Samples.answered())
        let chapter = package.project.outline.all[2]
        package.writing.count(WrittenWords(day: "2030-12-31", sections: [chapter: .init(added: 512, removed: 40)]))
        package.writing.count(WrittenWords(day: "2031-01-01", sections: [chapter: .init(added: 7)]))
        try package.save(to: file)
        let before = try contents(file)
        var opened = try ProjectPackage.open(file)
        #expect(opened.project == package.project && opened.writing == package.writing)
        #expect(opened.notices.map(\.kind) == [.missing])
        #expect(before.keys.contains("history/2030.json") && before.keys.contains("history/2031.json"))
        try opened.save()
        #expect(try contents(file) == before)
    }

    @Test("A day or a mark that can't be read costs nothing else, and stays in the file")
    func unreadableAnswer() throws {
        let id = UUID().uuidString.lowercased()
        let text = "{\"id\": \"\(id)\", \"kind\": \"later\", \"answer\": \"fact\", \"comesBack\": \"next spring\", \"real\": 1}"
        let json = try JSON(data: Data(text.utf8)), decision = try Decision(json: json, place: "test")
        #expect(decision.kind == .later && decision.comesBack == nil && !decision.isReal)
        #expect(decision.json == json)
    }

    /// The same steps, once by this program and once by one that does not understand what was added since.
    /// The files must say the same afterwards.
    @Test("A program that knows only 1.0 or 1.1 edits a new file like this one does, and keeps what is new", arguments: [0, 1], 0..<4 as Range<UInt64>)
    func olderProgram(_ minor: Int, _ batch: UInt64) throws {
        for seed in (batch * 40)..<(batch * 40 + 40) {
            var start = try RandomSession(seed: 900_000 + seed)
            for _ in 0..<40 { try start.advance() }
            func read(_ parts: [String: JSON]) throws -> Project {
                let (project, notices) = ProjectParts.decode(
                    try parts.mapValues { json in .success(try JSON(data: json.data)) }, fallbackID: start.project.id
                )
                #expect(notices == [], "seed \(seed)")
                return project
            }
            let hidden = OlderProgram.hide(ProjectParts.encode(start.project), after: minor)
            var older = try RandomSession(seed: seed, knowing: minor, with: read(hidden))
            var newer = try RandomSession(seed: seed, knowing: minor, with: start.project)
            #expect(older.project.decisions.allSatisfy { $0.comesBack == nil && !$0.isReal })
            if minor == 0 { #expect(older.project.decisions.allSatisfy { $0.names.isEmpty && $0.world == nil }) }
            #expect(older.project.board == nil)
            for _ in 0..<40 {
                try older.advance()
                try newer.advance()
            }
            #expect(older.log == newer.log, "seed \(seed)")
            let kept = try read(OlderProgram.reveal(ProjectParts.encode(older.project).merging(OlderProgram.unknownFiles(in: hidden)) { mine, _ in mine }))
            #expect(kept == newer.project, "seed \(seed)")
        }
    }

    @Test("Files under history that this version does not know are carried along")
    func olderSave() throws {
        // To a program that knows only 1.0, every file there is like this one.
        var package = ProjectPackage(project: try Samples.marked())
        try package.save(to: file)
        let odd = file.appending(path: "history/later.json"), words = Data("{\"weeks\": 3}".utf8)
        try FileManager.default.createDirectory(at: odd.deletingLastPathComponent(), withIntermediateDirectories: true)
        try words.write(to: odd)
        for round in 0..<3 {
            var opened = try ProjectPackage.open(file)
            opened.project.title = ExactString("Round \(round)")
            try opened.save()
        }
        #expect(try Data(contentsOf: odd) == words)
    }
}
