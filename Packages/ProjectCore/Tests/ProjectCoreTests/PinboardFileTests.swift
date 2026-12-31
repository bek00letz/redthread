import Foundation
@testable import ProjectFile
@testable import ProjectModel
import Testing

/// `board.json` in a book's file. It is a part like any other, so what is tested here is that it really goes through the
/// same rules: versions, pictures, damage, and files that arrive one by one.
@Suite("The pinboard in the file")
struct PinboardFileTests {
    var book: PictureRoomTests.Book
    var file: URL { book.file }
    var board: URL { file.appending(path: "board.json") }
    static let boards = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/boards", directoryHint: .isDirectory)

    init() throws { book = try PictureRoomTests.Book() }

    private var bytes: Data? { try? Data(contentsOf: board) }

    private func contents(_ url: URL) throws -> [String: Data] {
        try FileManager.default.subpathsOfDirectory(atPath: url.path).reduce(into: [:]) { found, path in
            found[path] = FileManager.default.contents(atPath: url.appending(path: path).path)
        }
    }

    @discardableResult
    private mutating func pin(_ content: Pin.Content) -> PinID {
        book.package.project.addPin(content, at: PinPlace(x: 12.5, y: -40), size: PinSize(width: 220, height: 96), ids: &book.ids)
    }

    /// Writes a board into the file as another program would, with a list of files that knows it.
    private func put(_ data: Data) throws {
        try data.write(to: board)
        try list { $0.files["board.json"] = Manifest.Entry(bytes: data.count, fingerprint: sha256(data)) }
    }

    private func list(_ change: (inout Manifest) -> Void) throws {
        let url = file.appending(path: "manifest.json")
        var manifest = try Manifest(json: JSON(data: Data(contentsOf: url)))
        change(&manifest)
        try manifest.json.data.write(to: url)
    }

    // MARK: When there is one

    @Test("A book without pins has no board and stays 1.2. The first pin makes it 1.3")
    mutating func firstPin() throws {
        try book.save()
        var opened = try ProjectPackage.open(file)
        #expect(opened.format == FormatVersion(major: 1, minor: 2) && bytes == nil && opened.project.board == nil && opened.notices == [])
        let before = try contents(file)
        try opened.save(options: PictureRoomTests.Book.options())
        #expect(try contents(file) == before)

        pin(.note("The tide table is wrong"))
        try book.save()
        opened = try ProjectPackage.open(file)
        #expect(opened.format == FormatVersion(major: 1, minor: 3) && opened.project == book.package.project && opened.notices == [])
        // Nothing else changed for it.
        let after = try contents(file)
        #expect(Set(after.keys).subtracting(before.keys) == ["board.json"])
        for path in before.keys where !["manifest.json", "project.json"].contains(path) { #expect(before[path] == after[path], "\(path)") }
        try opened.save(options: PictureRoomTests.Book.options())
        #expect(try contents(file) == after)
    }

    @Test("When the last pin goes, or Undo goes back before the first, the empty board stays in the file")
    mutating func staysEmpty() throws {
        for isUndone in [false, true] {
            var history = ProjectHistory()
            history.record("Pin", before: book.package.project)
            let one = pin(.note("One"))
            try book.save()
            if isUndone { _ = history.undo(&book.package.project) } else { try book.package.project.removePins([one]) }
            try book.save()
            #expect(try JSON(data: #require(bytes)) == .object(JSONObject(uncheckedMembers: [.init(key: "pins", value: .array([]))])))
            let opened = try ProjectPackage.open(file)
            #expect(opened.project.board == Pinboard() && opened.format.minor == 3 && opened.notices == [])
        }
    }

    @Test("A look at the file for the library sees the pins, so a book with nothing else in it isn't taken for a new one")
    func glance() throws {
        let folder = try TemporaryFolder(), url = folder.file("Only pins")
        var ids = IdentityMaker.repeatable(5), package = ProjectPackage(project: Project(id: ids.make()))
        #expect(package.project.isUntouched)
        let pin = package.project.addPin(.note("One"), at: PinPlace(x: 0, y: 0), ids: &ids)
        try package.save(to: url)
        let look = try #require(try ProjectGlance.look(at: url))
        #expect(look.project == package.project && !look.project.isUntouched && look.unreadable == [])
        try package.project.removePins([pin])
        try package.save()
        let later = try #require(try ProjectGlance.look(at: url, unless: look.stamp))
        #expect(later.project.isUntouched)
    }

    // MARK: Versions

    @Test("A version has the board of its day, and one from before the first pin leaves the board alone")
    mutating func versions() throws {
        // Made by an older program, or before anything was pinned. It is the same: it says nothing about a board.
        let without = book.version, first = pin(.note("One"))
        #expect(!without.parts.keys.contains("board.json"))
        let with = book.package.keepVersion(named: "One pin", at: PictureRoomTests.start, ids: &book.ids)
        try book.package.project.removePins([first])
        let empty = book.package.keepVersion(named: "No pins", at: PictureRoomTests.start, ids: &book.ids)
        pin(.note("Two"))
        try book.save()
        try book.reopen()
        #expect(with.parts["board.json"] != nil && empty.parts["board.json"] != nil)
        let now = book.package.project
        func back(_ version: ProjectVersion) throws -> Project {
            let (old, notices) = book.package.project(in: version)
            #expect(notices.allSatisfy { $0.kind != .damaged })
            var project = now
            project.goBack(to: old, asIn: version)
            return project
        }
        #expect(try back(without).board == now.board && back(without).sections != now.sections)
        #expect(try back(with).board?.pins.map(\.shows) == [.note("One")])
        #expect(try back(empty).board == Pinboard(), "It had no pins, and says so")

        // The board of that version can't be read any more. The one of today stays.
        try Data("{".utf8).write(to: file.appending(path: ProjectVersion.storedCopy(#require(with.parts["board.json"]))))
        let (old, notices) = book.package.project(in: with)
        #expect(notices.contains { $0.kind == .damaged && $0.path == "board.json" })
        var project = now
        project.goBack(to: old, asIn: with)
        #expect(project.board == now.board)
    }

    @Test("A book that has no board, and a version of it that does, is 1.3 as well")
    mutating func versionNeedsMore() throws {
        var other = book.package.project
        other.addPin(.note("Only there"), at: PinPlace(x: 0, y: 0), ids: &book.ids)
        book.package.keepVersion(of: other, named: "Other", reason: .replaced, at: PictureRoomTests.start, ids: &book.ids)
        try book.save()
        #expect(try ProjectPackage.open(file).format.minor == 3 && bytes == nil)
    }

    // MARK: Pictures

    @Test("A PDF on the board stays in the file, also for months, and so does one that only an older version still has pinned")
    mutating func usedByBoard() throws {
        func pdf(_ words: String) throws -> AssetName { try book.package.addPicture(Data("%PDF-1.7 \(words)".utf8), fileExtension: "pdf") }
        let pinned = try pdf("pinned"), older = try pdf("older"), unused = try pdf("unused")
        pin(.pdf(pinned, page: 3, name: "Harbour regulations"))
        let gone = pin(.pdf(older))
        book.package.keepVersion(named: "Two", at: PictureRoomTests.start, ids: &book.ids)
        try book.package.project.removePins([gone])
        for day in stride(from: 0.0, through: 60, by: 5) { try book.save(day: day) }
        #expect(book.has(pinned) && book.has(older) && !book.has(unused))
        try book.reopen()
        #expect(book.package.notices == [])
        let spare = try book.package.sparePictures(needs: PictureNeeds()).map(\.name)
        #expect(spare.contains(older) && !spare.contains(pinned))
        // Taken out of every version. The one on the board is shown, so it can't go this way.
        book.package.removePictures([pinned])
        #expect(throws: PictureDoubt.isShown) { try book.package.save(options: PictureRoomTests.Book.options(day: 61)) }
        try book.reopen()
        book.package.removePictures([older])
        try book.package.save(options: PictureRoomTests.Book.options(day: 61))
        #expect(!book.has(older) && book.has(pinned) && book.package.isRemoved(older))
    }

    @Test("A file that a pin shows and that isn't there is reported like a picture in the text")
    mutating func missingFile() throws {
        let name = try #require(AssetName(data: Data("%PDF lost".utf8), fileExtension: "pdf"))
        pin(.pdf(name))
        try book.save()
        #expect(try ProjectPackage.open(file).notices.map(\.path) == ["assets/\(name)"])
    }

    // MARK: Damage and late files

    @Test("A broken board costs nothing else, stays byte for byte, and is set aside when something new is pinned", arguments: try! names("broken") + ["empty"])
    mutating func broken(_ name: String) throws {
        let data = name == "empty" ? Data() : try Data(contentsOf: Self.boards.appending(path: "broken/\(name)"))
        try put(data)
        var opened = try ProjectPackage.open(file)
        #expect(opened.access == .editable && opened.project == book.package.project)
        #expect(opened.notices.map(\.kind) == [.damaged] && opened.notices.map(\.path) == ["board.json"])
        for round in 0..<3 {
            opened.project.title = ExactString("Round \(round)")
            try opened.save(options: PictureRoomTests.Book.options(day: Double(round) * 20))
            #expect(bytes == data)
            opened = try ProjectPackage.open(file)
            #expect(opened.notices.map(\.kind) == [.damaged])
        }
        opened.project.addPin(.note("New"), at: PinPlace(x: 0, y: 0), ids: &book.ids)
        if name == "empty" {
            // An empty file is only a place for what is to come. Nobody knows that yet, but nothing is lost either.
            try? opened.save()
        } else {
            try opened.save()
            let aside = try contents(file).filter { $0.key.hasPrefix("damaged/") && !$0.value.isEmpty }
            #expect(Array(aside.values) == [data] && aside.keys.allSatisfy { $0.hasSuffix("board.json") })
            #expect(try ProjectPackage.open(file).project == opened.project)
        }
    }

    static func names(_ folder: String) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: boards.appending(path: folder).path).filter { $0.hasSuffix(".json") }.sorted()
    }

    @Test("An odd board opens, and everything in it is still there after many saves", arguments: try! names("odd"))
    mutating func odd(_ name: String) throws {
        let data = try Data(contentsOf: Self.boards.appending(path: "odd/\(name)")), before = try JSON(data: data)
        try put(data)
        var opened = try ProjectPackage.open(file)
        #expect(opened.access == .editable && opened.project.board != nil && opened.project.problems() == [])
        let isRepaired = name == "twice.json", kinds = Set(opened.notices.map(\.kind))
        #expect(kinds == (isRepaired ? [.repeatedIdentity] : []) && opened.missingPictures() == [])
        let read = opened.project
        for round in 0..<3 {
            opened.project.title = ExactString("Round \(round)")
            try opened.save(options: PictureRoomTests.Book.options())
            opened = try ProjectPackage.open(file)
            #expect(opened.project.board == read.board && opened.notices == [], "Repaired once, and then no more")
        }
        let after = try JSON(data: #require(bytes))
        if !isRepaired { #expect(Self.lost(before, after, "board") == []) }
        // Working beside it changes none of it.
        let pin = opened.project.addPin(.note("New"), at: PinPlace(x: 0, y: 0), ids: &book.ids)
        try opened.project.removePins([pin])
        #expect(opened.project.board == read.board)
    }

    /// What one says and the other doesn't. Numbers may be spelled differently, and nothing is as good as null.
    private static func lost(_ before: JSON, _ after: JSON?, _ place: String) -> [String] {
        switch (before, after) {
        case (.null, _): return []
        case (.object(let old), .object(let new)?): return old.members.flatMap { lost($0.value, new[$0.key], "\(place).\($0.key)") }
        case (.array(let old), .array(let new)?) where old.count == new.count:
            return zip(old, new).enumerated().flatMap { lost($1.0, $1.1, "\(place)[\($0)]") }
        case (.number(let old), .number(let new)?):
            return Double(old.string).map { abs($0 - (Double(new.string) ?? .infinity)) <= abs($0) * 1e-12 } == true ? [] : [place]
        case (.string(""), nil): return []
        default: return before == after ? [] : [place]
        }
    }

    @Test("Threads follow a pin whose identity had to change")
    func repeated() throws {
        let data = try Data(contentsOf: Self.boards.appending(path: "odd/twice.json"))
        try put(data)
        let board = try #require(try ProjectPackage.open(file).project.board)
        #expect(board.pins.map(\.shows) == [.note("first"), .note("second"), .note("third")] && Set(board.identities).count == 6)
        #expect(board.threads.allSatisfy { Set([$0.from, $0.to]) == [board.pins[0].id, board.pins[2].id] })
        #expect(try ProjectPackage.open(file).project.board == board, "The same every time")
    }

    /// The file as another Mac saved it, with another board, and here the list came before the board.
    private mutating func boardFromElsewhere(isOlderThere: Bool) throws -> (board: Data, old: Data?) {
        if isOlderThere { pin(.note("Old")) }
        try book.save()
        let old = bytes
        var there = try ProjectPackage.open(file)
        there.project.addPin(.note("From there"), at: PinPlace(x: 0, y: 0), ids: &book.ids)
        try there.save(options: PictureRoomTests.Book.options())
        let new = try #require(bytes)
        if let old { try old.write(to: board) } else { try FileManager.default.removeItem(at: board) }
        return (new, old)
    }

    @Test("A board that is still to come is waited for, goes on being announced, and is taken in when it is there", arguments: [false, true])
    mutating func late(isOlderThere: Bool) throws {
        let (new, old) = try boardFromElsewhere(isOlderThere: isOlderThere)
        var opened = try ProjectPackage.open(file)
        #expect(opened.awaited == ["board.json"] && opened.isWaiting && !opened.isHeldUp)
        #expect(opened.notices.map(\.kind) == [isOlderThere ? .notAsListed : .missing])
        opened.project.title = "Written meanwhile"
        try opened.save()
        #expect(bytes == old, "The save left it alone")
        opened = try ProjectPackage.open(file)
        #expect(opened.awaited == ["board.json"], "Still announced")
        // Something may be on it that nobody here knows, so no picture goes by itself.
        #expect(try opened.sparePictures(needs: PictureNeeds()).allSatisfy(\.mayBeInLatePart))
        try new.write(to: board)
        opened.project.title = "Written on"
        try opened.save()
        #expect(bytes == new && opened.project.board?.pins.last?.shows == .note("From there") && opened.awaited == [] && opened.notices == [])
    }

    @Test("Whoever pins where another board is still to come is not overwritten, and can decide", arguments: [false, true])
    mutating func pinnedMeanwhile(isOlderThere: Bool) throws {
        let (new, old) = try boardFromElsewhere(isOlderThere: isOlderThere)
        var opened = try ProjectPackage.open(file)
        opened.project.addPin(.note("Mine"), at: PinPlace(x: 0, y: 0), ids: &book.ids)
        #expect(opened.isHeldUp)
        #expect(throws: PackageError.changedOnDisk) { try opened.save() }
        #expect(bytes == old)
        opened.keepWhatIsHere()
        #expect(!opened.isHeldUp)
        try opened.save()
        #expect(opened.awaited == [] && opened.project.board?.pins.last?.shows == .note("Mine"))
        #expect(try ProjectPackage.open(file).project == opened.project)
        // It comes after all.
        try new.write(to: board)
        var later = try ProjectPackage.open(file)
        later.passOver(opened.passedOver.isEmpty ? ["board.json": sha256(new)] : opened.passedOver)
        #expect(later.cameAfterAll == ["board.json": sha256(new)])
        #expect(later.project.board?.pins.last?.shows == .note("From there"))
    }

    // MARK: The journal

    @Test("Pins come back after a crash, and so does the PDF that was in no file yet")
    mutating func journal() throws {
        pin(.note("Saved"))
        try book.save()
        try book.reopen()
        let folder = book.folder.file("Journal")
        var journal = try RecoveryJournal(folder: folder)
        try journal.reset(to: book.package)
        let pdf = Data("%PDF-1.7 not saved".utf8), name = try book.package.addPicture(pdf, fileExtension: "pdf")
        let one = pin(.pdf(name)), two = pin(.note("Not saved"))
        try journal.record(book.package)
        try book.package.project.tiePins(one, two, ids: &book.ids)
        try journal.record(book.package)
        guard case .unsavedChanges(let recovered) = try RecoveryJournal(folder: folder).recover(for: ProjectPackage.open(file)) else {
            Issue.record("Nothing was recovered")
            return
        }
        #expect(recovered.project == book.package.project && recovered.notices == [])
        #expect(try recovered.picture(name) == pdf)
        // A journal from before the first pin says nothing of a board, and doesn't take the one in the file away.
        try journal.reset(to: book.package)
        let whole = try #require(try RecoveryJournal(folder: folder).recoverWithoutFile())
        #expect(whole.project == book.package.project)
    }

    @Test("Taking off the last pin comes back after a crash as well, and doesn't look like a board that is missing")
    mutating func journalOfEmpty() throws {
        let one = pin(.note("Saved"))
        try book.save()
        try book.reopen()
        var journal = try RecoveryJournal(folder: book.folder.file("Journal"))
        try journal.reset(to: book.package)
        try book.package.project.removePins([one])
        try journal.record(book.package)
        guard case .unsavedChanges(let recovered) = try RecoveryJournal(folder: book.folder.file("Journal")).recover(for: ProjectPackage.open(file)) else {
            Issue.record("Nothing was recovered")
            return
        }
        #expect(recovered.project.board == Pinboard())
    }
}
