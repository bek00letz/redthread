import Foundation
import InventedText
import ProjectFile
import ProjectModel
import Synchronization
import Testing
@testable import ProjectSession

@MainActor
@Suite("The library")
struct LibraryTests {
    let desk: Desk
    let library: ProjectLibrary

    init() throws {
        desk = try Desk()
        library = Self.library(desk)
    }

    /// Its Trash is a folder of the test's own.
    private static func library(_ desk: Desk) -> ProjectLibrary {
        let bin = desk.url.appending(path: ".Trash", directoryHint: .isDirectory)
        return ProjectLibrary(folders: desk.folders) { url in
            try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: url, to: bin.appending(path: url.lastPathComponent))
        }
    }

    private func project(_ title: String) throws -> Project {
        var ids = IdentityMaker(), project = Project(id: ids.make(), title: ExactString(title), author: "Nobody")
        let id = try project.addSection(role: .chapter, ids: &ids)
        try project.type("Four words of text.", replacing: 0..<0, in: id, ids: &ids)
        return project
    }

    private func item(_ title: String) throws -> LibraryProject { try #require(library.projects.first { $0.title == title }) }

    private func everything(in folder: URL) throws -> [String: Data?] {
        var found: [String: Data?] = [:]
        for path in try FileManager.default.subpathsOfDirectory(atPath: folder.path) {
            found.updateValue(try? Data(contentsOf: folder.appending(path: path)), forKey: path)
        }
        return found
    }

    @Test("Shows what each file says, remembers it, and leaves the files and journals alone")
    func shows() async throws {
        let url = try desk.save(try project("One"), as: "First")
        let before = try everything(in: url)
        try await library.add(url)
        let one = try item("One")
        #expect(one.author == "Nobody" && one.words == 4 && one.form == .novel && one.state == .here && !one.hasTwin)
        #expect(one.url?.lastPathComponent == "First.project")
        #expect(try everything(in: url) == before)
        #expect(desk.journals.isEmpty)

        // The next launch shows it before it has looked.
        let next = Self.library(desk)
        var first: LibraryProject?
        next.observe(desk) { if first == nil { first = next.projects.first } }
        await next.refresh()
        #expect(first?.title == "One" && first?.state == .notCheckedYet)
        #expect(next.projects.map(\.state) == [.here])

        // The list is lost. Nothing else is, and the file can come back to it.
        try FileManager.default.removeItem(at: desk.folders.library)
        let rebuilt = Self.library(desk)
        await rebuilt.refresh()
        #expect(rebuilt.projects.isEmpty)
        try await rebuilt.add(url)
        #expect(rebuilt.projects.first?.title == "One")
        #expect(try everything(in: url) == before)
    }

    @Test("A file is followed when it moves, also through a save, and is one entry however often it is noted")
    func follows() async throws {
        let one = try project("One"), url = try desk.save(one, as: "First")
        await library.note(url, project: one.id, opened: .now)
        let id = try item("One").id
        let session = try desk.open(url)
        try session.type(" More words.")
        try await session.save(to: url)
        await library.note(url, project: one.id)
        await library.refresh()
        #expect(try item("One").words == 6)

        let moved = desk.file("Renamed")
        try FileManager.default.moveItem(at: url, to: moved)
        await library.refresh()
        #expect(try item("One").state == .here)
        #expect(try item("One").url?.lastPathComponent == "Renamed.project")
        #expect(try item("One").movedFrom?.lastPathComponent == "First.project")
        #expect(try await library.locate(id).lastPathComponent == "Renamed.project")
        await library.note(moved, project: one.id, opened: .now)
        #expect(library.projects.map(\.id) == [id])
        #expect(try item("One").movedFrom == nil)

        // Copied away and deleted here: opening the copy finds the entry again.
        let copy = desk.file("Copied")
        try FileManager.default.copyItem(at: moved, to: copy)
        try FileManager.default.removeItem(at: moved)
        await library.refresh()
        #expect(try item("One").state == .missing(.gone))
        await library.note(copy, project: one.id, opened: .now)
        await library.refresh()
        #expect(library.projects.map(\.id) == [id] && library.projects[0].state == .here)
        await session.close()
    }

    @Test("Names the section the author was last in, also while the file is away, and only when that is true")
    func lastSection() async throws {
        let novel = try InventedText.novel(), url = try desk.save(novel, as: "Ferry")
        let crossing = novel.outline[.body][0].children[0].section, untitled = novel.outline[.body][1].children[1].section
        try await library.add(url)
        #expect(library.projects[0].lastSection == nil, "Never opened here")

        var session = try desk.open(url)
        await library.note(url, project: novel.id, opened: .now)
        func be(in id: SectionID) async {
            let spot = WritingPlace.Spot(block: session.project.sections[id]!.blocks[0].id, offset: 0)
            session.memory.place = WritingPlace(section: id, caret: spot)
            await session.flush()
        }
        await be(in: crossing)
        await library.refresh()
        #expect(library.projects[0].lastSection == "The crossing")
        // Moving on without writing anything counts too, and a save from here keeps it.
        await be(in: untitled)
        try session.type("More.", in: untitled)
        try await session.save(to: url)
        await library.note(url, project: novel.id)
        await library.refresh()
        #expect(library.projects[0].lastSection == "Chapter 5")
        await session.close()

        // A copy was not worked on, so it says nothing.
        let copy = desk.file("Copy")
        try FileManager.default.copyItem(at: url, to: copy)
        try await library.add(copy)
        #expect(library.projects.map(\.lastSection).sorted { ($0 ?? "") < ($1 ?? "") } == [nil, "Chapter 5"])
        try await library.remove(try #require(library.projects.first { $0.lastSection == nil }).id)

        // Away, and after a new launch.
        try FileManager.default.removeItem(at: url)
        let next = Self.library(desk)
        await next.refresh()
        #expect(next.projects[0].state == .missing(.gone) && next.projects[0].lastSection == "Chapter 5")
        // "Find it" leads the entry to the copy.
        #expect(try await next.add(copy) == next.projects[0].id)
        #expect(next.projects.count == 1 && next.projects[0].state == .here)

        // Opened here, then changed on another Mac.
        session = try desk.open(copy)
        await next.note(copy, project: novel.id, opened: .now)
        await next.refresh()
        #expect(next.projects[0].lastSection == "Chapter 5")
        await session.close()
        var other = try ProjectPackage.open(copy)
        other.project.title = "From elsewhere"
        try other.save()
        await next.refresh()
        #expect(next.projects[0].title == "From elsewhere" && next.projects[0].lastSection == nil)

        // The section is gone.
        session = try desk.open(copy)
        try session.change("Delete") { project, _ in
            try project.deleteSection(untitled)
            return nil
        }
        try await session.save(to: copy)
        await next.note(copy, project: novel.id, opened: .now)
        await next.refresh()
        #expect(next.projects[0].state == .here && next.projects[0].lastSection == nil)
        await session.close()
    }

    @Test("Two files that are the same project are two entries with journals of their own")
    func twins() async throws {
        let one = try project("One"), url = try desk.save(one, as: "First"), copy = desk.file("First copy")
        try FileManager.default.copyItem(at: url, to: copy)
        let first = try desk.open(url), second = try desk.open(copy)
        try first.type(" In the first.")
        try second.type(" In the second.")
        await first.flush()
        await second.flush()
        let journals = try everything(in: desk.folders.journals)
        for url in [url, copy] { await library.note(url, project: one.id, opened: .now) }
        await library.refresh()
        #expect(library.projects.count == 2 && library.projects.allSatisfy { $0.hasTwin && $0.state == .here })
        #expect(Set(library.projects.compactMap { $0.url?.lastPathComponent }) == ["First.project", "First copy.project"])
        #expect(try everything(in: desk.folders.journals) == journals)

        // An open one is not thrown away. The other is, and only that.
        let entry = try #require(library.projects.first { $0.url?.lastPathComponent == "First copy.project" })
        await #expect(throws: LibraryFailure.isOpen) { try await library.moveToTrash(entry.id, at: entry.url) }
        await desk.crash(second)
        await #expect(throws: LibraryFailure.isElsewhere(entry.url!)) { try await library.moveToTrash(entry.id, at: url) }
        let reading = try desk.noteReading(one.id)
        try await library.moveToTrash(entry.id, at: entry.url)
        #expect(FileManager.default.fileExists(atPath: reading.path), "The other copy still has a use for it")
        #expect(FileManager.default.fileExists(atPath: url.path) && !FileManager.default.fileExists(atPath: copy.path))
        #expect(library.projects.count == 1 && !library.projects[0].hasTwin)
        #expect(try everything(in: desk.folders.journals) == journals, "Unsaved writing waits in case the file returns")
        await first.close()
        try await library.moveToTrash(library.projects[0].id, at: url)
        #expect(!FileManager.default.fileExists(atPath: reading.path))
    }

    @Test("Each kind of trouble is told apart, and never hides the others")
    func troubles() async throws {
        let names = ["Good", "Gone", "Newer", "Part", "Order", "Nothing", "Replaced", "Trashed", "Locked"]
        var urls: [String: URL] = [:]
        for name in names {
            let project = try project(name)
            urls[name] = try desk.save(project, as: name)
            await library.note(urls[name]!, project: project.id)
        }
        func write(_ text: String, _ path: String, _ name: String) throws {
            try Data(text.utf8).write(to: urls[name]!.appending(path: path))
        }
        let files = FileManager.default
        try files.removeItem(at: urls["Gone"]!)
        let manifest = try String(contentsOf: urls["Newer"]!.appending(path: "manifest.json"), encoding: .utf8)
        try write(manifest.replacingOccurrences(of: "\"major\": 1", with: "\"major\": 9"), "manifest.json", "Newer")
        let chapter = try files.contentsOfDirectory(atPath: urls["Part"]!.appending(path: "sections").path)[0]
        try write("{", "sections/\(chapter)", "Part")
        try write("{", "project.json", "Order")
        for path in try files.contentsOfDirectory(atPath: urls["Nothing"]!.path) {
            try files.removeItem(at: urls["Nothing"]!.appending(path: path))
        }
        try files.removeItem(at: urls["Replaced"]!)
        _ = try desk.save(try project("Another"), as: "Replaced")
        let bin = desk.url.appending(path: ".Trash", directoryHint: .isDirectory)
        try files.createDirectory(at: bin, withIntermediateDirectories: true)
        try files.moveItem(at: urls["Trashed"]!, to: bin.appending(path: "Trashed.project"))
        let lock = urls["Locked"]!.appending(path: "project.json").path
        try files.setAttributes([.posixPermissions: 0], ofItemAtPath: lock)
        defer { try? files.setAttributes([.posixPermissions: 0o644], ofItemAtPath: lock) }

        // What the list itself keeps can be damaged too, or come from a newer version.
        let shelf = desk.folders.library
        try Data("{".utf8).write(to: shelf.appending(path: "\(UUID().uuidString).json"))

        let library = Self.library(desk)
        await library.refresh()
        let states = Dictionary(uniqueKeysWithValues: library.projects.map { ($0.title, $0.state) })
        #expect(states == [
            "Good": .here, "Gone": .missing(.gone), "Newer": .newer(FormatVersion(major: 9, minor: FormatVersion.current.minor)), "Part": .damaged(.parts(1)),
            "Order": .damaged(.readOnly), "Nothing": .damaged(.everything), "Replaced": .missing(.replaced),
            "Trashed": .missing(.inTrash), "Locked": .missing(.notAllowed),
        ])
        for item in library.projects {
            if case .missing(let missing) = item.state {
                await #expect(throws: LibraryFailure.missing(missing)) { try await library.moveToTrash(item.id, at: item.url) }
                await #expect(throws: LibraryFailure.missing(missing)) { _ = try await library.locate(item.id) }
            }
            let before = try everything(in: desk.url)
            try await library.remove(item.id)
            let after = try everything(in: desk.url)
            #expect(before.filter { !$0.key.hasPrefix("Work/Library") } == after.filter { !$0.key.hasPrefix("Work/Library") })
        }
        #expect(library.projects.isEmpty)
        await #expect(throws: LibraryFailure.notAProject) { try await library.add(bin) }
        await #expect(throws: LibraryFailure.missing(.gone)) { try await library.add(urls["Gone"]!) }
    }

    @Test("Find it leads a missing project to its file, and never to another project")
    func findIt() async throws {
        let one = try project("One"), url = try desk.save(one, as: "First"), copy = desk.file("Kept")
        try await library.add(url)
        let id = try item("One").id
        try FileManager.default.copyItem(at: url, to: copy)
        try FileManager.default.removeItem(at: url)
        await library.refresh()
        let other = try desk.save(try project("Two"), as: "Other")
        await #expect(throws: LibraryFailure.isAnother("Two")) { try await library.find(id, at: other) }
        await #expect(throws: LibraryFailure.missing(.gone)) { try await library.find(id, at: url) }
        #expect(library.projects.map(\.title) == ["One"] && library.projects[0].isMissing)
        #expect(try await library.find(id, at: copy) == id)
        #expect(library.projects.count == 1 && library.projects[0].state == .here)
        #expect(library.projects[0].url?.lastPathComponent == "Kept.project")

        // The file that was missing is one the list has already. Then one row is enough.
        let second = desk.file("Second")
        try FileManager.default.copyItem(at: copy, to: second)
        let twin = try await library.add(second)
        try FileManager.default.removeItem(at: copy)
        await library.refresh()
        #expect(try await library.find(id, at: second) == twin)
        #expect(library.projects.map(\.id) == [twin])
    }

    @Test("What was taken off the list can be put back, also when its file is missing")
    func putBack() async throws {
        let one = try project("One"), url = try desk.save(one, as: "First")
        await library.note(url, project: one.id, opened: .now)
        try FileManager.default.removeItem(at: url)
        await library.refresh()
        let before = library.projects
        let removed = try await library.remove(before[0].id)
        #expect(library.projects.isEmpty)
        await library.putBack(removed)
        #expect(library.projects == before)
        let next = Self.library(desk)
        await next.load()
        #expect(next.projects.map(\.title) == ["One"])

        // Added again meanwhile: there is one row, not two.
        let again = try await library.remove(before[0].id)
        _ = try desk.save(one, as: "First")
        try await library.add(url)
        await library.putBack(again)
        #expect(library.projects.count == 1)
    }

    @Test("Everything of a project is read when it has to come from iCloud, and stopping is no error")
    func download() async throws {
        let url = try desk.save(try project("One"), as: "First")
        #expect(try await library.download(url))
        await #expect(throws: LibraryFailure.self) { _ = try await library.download(desk.file("Nowhere")) }
        let stopped = Task { () -> Bool? in
            withUnsafeCurrentTask { $0?.cancel() }
            return try? await library.download(url)
        }
        #expect(await stopped.value == false)
    }

    @Test("Projects without a name are there with their newest writing, and go to the Trash with it")
    func unnamed() async throws {
        let session = try desk.new()
        try session.type("Saved words.")
        try await session.saveUnnamed()
        try session.type(" And newer ones.")
        await session.flush()
        await library.refresh()
        let item = try #require(library.projects.first)
        #expect(item.state == .unnamed && item.words == 5 && item.url == nil && item.lastSection == nil)
        session.memory.place = WritingPlace(
            section: session.firstChapter, caret: WritingPlace.Spot(block: session.project.sections[session.firstChapter]!.blocks[0].id, offset: 0)
        )
        await session.flush()
        await library.refresh()
        #expect(library.projects.first?.lastSection == "Chapter 1")
        await #expect(throws: LibraryFailure.hasNoName) { try await library.remove(item.id) }
        await #expect(throws: LibraryFailure.isOpen) { try await library.moveToTrash(item.id, at: nil) }

        await desk.crash(session)
        let reading = try desk.noteReading(session.project.id)
        try await library.moveToTrash(item.id, at: nil)
        #expect(library.projects.isEmpty && desk.folders.unnamedProjects().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: reading.path))
        let thrown = try ProjectPackage.open(desk.url.appending(path: ".Trash/Draft.project"))
        #expect(thrown.project == session.project)
    }

    @Test("If the Trash refuses, everything stays")
    func trashRefuses() async throws {
        let library = ProjectLibrary(folders: desk.folders) { _ in throw CocoaError(.fileWriteNoPermission) }
        let session = try desk.new()
        try session.type("Only here.")
        await session.flush()
        await desk.crash(session)
        try await library.add(try desk.save(try project("One"), as: "First"))
        await library.refresh()
        #expect(library.projects.count == 2)
        for item in library.projects {
            await #expect(throws: LibraryFailure.self) { try await library.moveToTrash(item.id, at: item.url) }
        }
        await library.refresh()
        #expect(library.projects.count == 2)
        #expect(try OpenedProject.openUnnamed(session.project.id, folders: desk.folders)?.package.project == session.project)
    }

    @Test("Many projects never hold up the main thread, also while files change under it")
    func many() async throws {
        for number in 0..<60 { try await library.add(try desk.save(try project("Project \(number)"), as: "\(number)")) }
        let library = Self.library(desk), clock = ContinuousClock()
        let isDone = Mutex(false), urls = (0..<5).map { desk.file("\($0)") }
        let changing = Task.detached {
            var round = 0
            while !isDone.withLock({ $0 }) {
                for url in urls {
                    guard var package = try? ProjectPackage.open(url) else { continue }
                    package.project.author = ExactString("Round \(round)")
                    try? package.save()
                }
                round += 1
            }
        }
        var longest = Duration.zero
        let looking = Task { await library.refresh() }
        let watching = Task {
            while !isDone.withLock({ $0 }) {
                let start = clock.now
                try? await Task.sleep(for: .milliseconds(5))
                longest = max(longest, clock.now - start)
            }
        }
        await looking.value
        isDone.withLock { $0 = true }
        await changing.value
        await watching.value
        print("LIBRARY: the main thread was never held for more than \(longest)")
        #expect(longest < .milliseconds(500))
        await library.refresh()
        #expect(library.projects.count == 60 && library.projects.allSatisfy { $0.state == .here && $0.words == 4 })
    }

    @Test("A drive that is taken away is told apart from a deleted file", .enabled(if: SmallDrive.isAllowed))
    func drive() async throws {
        let drive = try SmallDrive(in: desk.url), one = try project("One")
        let url = drive.url.appending(path: "One.project", directoryHint: .isDirectory)
        var package = ProjectPackage(project: one)
        try package.save(to: url)
        await library.note(url, project: one.id)
        try drive.disconnect()
        await library.refresh()
        #expect(try item("One").state == .missing(.driveIsAway))
        // A copy on this Mac is a second file, not the one on the drive.
        await library.note(try desk.save(one, as: "Copy"), project: one.id)
        #expect(library.projects.count == 2)
        try drive.connect()
        await library.refresh()
        #expect(library.projects.allSatisfy { $0.state == .here && $0.hasTwin })
    }

    @Test("A list that cannot be written still works, says so, and is written later")
    func cannotKeep() async throws {
        try Data().write(to: desk.folders.library)
        try await library.add(try desk.save(try project("One"), as: "First"))
        #expect(!library.isKept && library.projects.count == 1)
        try FileManager.default.removeItem(at: desk.folders.library)
        await library.refresh()
        #expect(library.isKept)
        let next = Self.library(desk)
        await next.refresh()
        #expect(next.projects.count == 1)
    }
}
