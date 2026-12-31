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
        #expect(read.format == FormatVersion(major: 1, minor: 2), "Nothing of 1.3 is in it, so nothing needs that number")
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

    @Test("What the author chose for printing is kept, and what this version doesn't know in it can't harm a project")
    func pages() throws {
        var package = ProjectPackage(project: try Samples.answered())
        #expect(package.project.pages == nil)
        try package.save(to: file)
        #expect(try !String(decoding: Data(contentsOf: file.appending(path: "project.json")), as: UTF8.self).contains("\"pages\""))
        #expect(package.format == FormatVersion(major: 1, minor: 2))
        // In a version alone it already needs the number.
        var other = package, ids = IdentityMaker.repeatable(5)
        other.project.pages = PagePlan(kind: .book, size: .a5)
        other.keepVersion(named: "With pages", at: Date(timeIntervalSince1970: 1_900_000_000), ids: &ids)
        other.project.pages = nil
        try other.save(to: folder.file("Other"))
        #expect(try ProjectPackage.open(folder.file("Other")).format == FormatVersion(major: 1, minor: 3))

        package.project.pages = PagePlan(kind: .book, size: .a5)
        try package.save()
        #expect(package.format == FormatVersion(major: 1, minor: 3))
        let read = try ProjectPackage.open(file).project
        #expect(read == package.project && read.pages?.kind == .book && read.pages?.size == .a5)

        for text in [#"{"design": "scroll", "size": 7, "ribbon": [1, 2]}"#, #"["a5"]"#, "3", #""book""#] {
            let odd = try JSON(data: Data(text.utf8)), url = file.appending(path: "project.json")
            guard case .object(var fields) = try JSON(data: Data(contentsOf: url)) else { continue }
            fields["pages"] = odd
            let result = ProjectParts.decode(["project.json": .success(.object(fields))], fallbackID: read.id)
            var project = result.project
            #expect(!result.notices.contains { $0.kind == .damaged } && project.title == read.title, "\(text)")
            #expect(project.pages?.size == nil)
            #expect(try JSON(data: #require(ProjectParts.encode(project)["project.json"]).data) == .object(fields), "\(text)")
            project.pages?.choose(.manuscript, .letter)
            #expect(project.pages?.kind == .manuscript && project.pages?.size == .letter)
            guard case .object(let before) = odd else { continue }
            guard case .object(let after)? = project.pages?.json else { Issue.record("Nothing was chosen"); continue }
            #expect(after["ribbon"] == before["ribbon"] && after["ribbon"] != nil)
        }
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
