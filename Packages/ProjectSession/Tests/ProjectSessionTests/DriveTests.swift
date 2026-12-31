import Foundation
import InventedText
@testable import ProjectFile
import ProjectModel
import Testing
@testable import ProjectSession

/// Real small drives that are pulled out and filled up. They take a while, so only when asked for: TEST_DRIVES=1.
@Suite("Drives", .serialized, .enabled(if: ProcessInfo.processInfo.environment["TEST_DRIVES"] != nil)) @MainActor
struct DriveTests {
    let desk: Desk
    init() throws { desk = try Desk() }

    @Test("Pulling out the drive at any step of a save loses nothing", arguments: ["HFS+", "ExFAT", "MS-DOS FAT32", "APFS"])
    func pulled(_ system: String) async throws {
        let drive = try TestDrive(in: desk.url, system: system)
        for (number, stop) in ["checked", "staged", "sealed", "validated", "movedAside", "replaced"].enumerated() {
            let url = drive.url.appending(path: "Novel \(number).project")
            var first = ProjectPackage(project: try InventedText.novel())
            try first.save(to: url)
            let session = try desk.open(url)
            try session.type(" WRITTENLATER")
            var copy = await session.snapshot()
            try? copy.save(options: SaveOptions(safeFolder: desk.folders.arriving)) { step in
                if "\(step)" == stop { try drive.disconnect() }
            }
            await desk.crash(session)
            // Away, it is only out of sight.
            if !FileManager.default.fileExists(atPath: drive.url.path) {
                let held = try OpenedProject.openMissing(session.project.id, folders: desk.folders)
                #expect(held == nil || held?.package.project == session.project, "\(system), \(stop)")
                desk.letGo()
                try drive.connect()
            }
            let again = try? desk.open(url)
            #expect((again?.wholeText ?? "").contains("WRITTENLATER") || desk.unnamedText().contains("WRITTENLATER"), "\(system), \(stop)")
            desk.letGo()
            try? FileManager.default.removeItem(at: desk.folders.root)
            try? FileManager.default.removeItem(at: url)
        }
    }

    @Test("A full drive keeps the file as it was, and works again when there is room", arguments: ["HFS+", "ExFAT", "APFS"])
    func full(_ system: String) async throws {
        let drive = try TestDrive(in: desk.url, system: system), url = drive.url.appending(path: "Novel.project")
        var first = ProjectPackage(project: try InventedText.novel())
        try first.save(to: url)
        let session = try desk.open(url)
        try drive.fill()
        for round in 0..<3 {
            try session.type(" ROUND\(round)")
            try? await session.save(to: url)
            #expect(session.isSafe || !session.trouble.isEmpty)
            #expect(try ProjectPackage.open(url).project.sections.count == session.project.sections.count)
        }
        // Some drives find room for one more. Then the version is really there.
        if let version = try? await session.saveVersion(named: "Full") {
            #expect(try ProjectPackage.open(url).versions().versions.map(\.id) == [version.id])
        }
        try drive.makeRoom()
        try await session.save(to: url)
        #expect(try ProjectPackage.open(url).project == session.project)
        await session.close()
    }

    @Test("A stick is lost: the writing is in the library, a copy can be opened, and the stick still gets its own")
    func lostStick() async throws {
        let drive = try TestDrive(in: desk.url, system: "ExFAT"), url = drive.url.appending(path: "Novel.project")
        var first = ProjectPackage(project: try InventedText.novel())
        try first.save(to: url)
        let session = try desk.open(url), library = ProjectLibrary(folders: desk.folders)
        await library.note(url, project: session.project.id, opened: .now)
        try drive.disconnect()
        try session.type(" ANHOURSWORK", in: session.chapters[0])
        await session.flush()
        #expect(session.isSafe)
        await session.close(isQuitting: true)
        desk.letGo()
        await library.refresh()
        let row = try #require(library.projects.first), writing = try #require(row.unsaved)
        #expect(library.projects.count == 1 && row.state == .missing(.driveIsAway) && row.opensCopy, "One row, the one of its file")
        // Off the list it still doesn't wait unseen.
        try await library.remove(row.id)
        #expect(library.projects.map(\.unsaved) == [writing])
        let copy = try await library.copyUnsaved(writing)
        #expect(desk.unnamedText().contains("ANHOURSWORK"))
        desk.letGo()
        try drive.connect()
        #expect(try desk.open(url).wholeText.contains("ANHOURSWORK"))
        #expect(desk.folders.unnamedProjects() == [copy], "The copy is the author's")
    }

    @Test("The number of a deleted file is given to the next one", arguments: ["ExFAT", "MS-DOS FAT32", "HFS+"])
    func numbers(_ system: String) async throws {
        let drive = try TestDrive(in: desk.url, system: system)
        let one = drive.url.appending(path: "Novel.project"), two = drive.url.appending(path: "Novel copy.project")
        var first = ProjectPackage(project: try InventedText.novel())
        try first.save(to: one)
        try FileManager.default.copyItem(at: one, to: two)
        let a = try desk.open(one), b = try desk.open(two), chapter = a.chapters[0]
        try a.type(" ONLYINONE", in: chapter)
        try b.type(" ONLYINTWO", in: chapter)
        await a.flush()
        await b.flush()
        desk.letGo()
        try drive.disconnect()
        try drive.connect()
        let twoAgain = try desk.open(two), oneAgain = try desk.open(one)
        #expect(oneAgain.text(chapter).contains("ONLYINONE") && !oneAgain.text(chapter).contains("ONLYINTWO"))
        #expect(twoAgain.text(chapter).contains("ONLYINTWO") && !twoAgain.text(chapter).contains("ONLYINONE"))
        await twoAgain.close(isQuitting: true)
        await oneAgain.close(isQuitting: true)
        desk.letGo()
        try FileManager.default.removeItem(at: one)
        let three = drive.url.appending(path: "Novel third.project")
        try FileManager.default.copyItem(at: two, to: three)
        let third = try desk.open(three)
        #expect(!third.text(chapter).contains("ONLYINONE") && desk.unnamedText().contains("ONLYINONE"))
    }

    @Test("A stick that got another name on another computer is still the same stick", arguments: ["ExFAT", "MS-DOS FAT32", "HFS+", "APFS"])
    func renamed(_ system: String) async throws {
        let drive = try TestDrive(in: desk.url, system: system), url = drive.url.appending(path: "Novel.project")
        let two = drive.url.appending(path: "Novel copy.project")
        var first = ProjectPackage(project: try InventedText.novel())
        try first.save(to: url)
        try FileManager.default.copyItem(at: url, to: two)
        let session = try desk.open(url)
        try session.type(" UNSAVED")
        await session.flush()
        desk.letGo()
        try drive.rename()
        let copy = try desk.open(drive.url.appending(path: "Novel copy.project"))
        #expect(!copy.wholeText.contains("UNSAVED") && copy.waiting.isEmpty)
        let again = try desk.open(drive.url.appending(path: "Novel.project"))
        #expect(again.wholeText.contains("UNSAVED") && again.waiting.isEmpty)
        try await again.save(to: drive.url.appending(path: "Novel.project"))
        await again.close()
        await copy.close()
        #expect(desk.journals.isEmpty && desk.folders.unnamedProjects().isEmpty)
    }

    @Test("With the Mac's own disk full a book opens with its unsaved writing, and nothing of it goes")
    func ownDiskFull() async throws {
        let drive = try TestDrive(in: desk.url, system: "APFS")
        let folders = WorkFolders(root: drive.url.appending(path: "Work"), fileExtension: "project")
        func letGo() {
            for name in (try? FileManager.default.contentsOfDirectory(atPath: folders.journals.path)) ?? [] {
                JournalClaims.release(folders.journals.appending(path: name, directoryHint: .isDirectory))
            }
        }
        let url = drive.url.appending(path: "Novel.project")
        var first = ProjectPackage(project: try InventedText.novel())
        try first.save(to: url)
        var session = ProjectSession(try OpenedProject.open(url, folders: folders))
        try session.type(" BEFOREFULL")
        await session.flush()
        try drive.fill()
        for _ in 0..<2 {
            letGo()
            session = ProjectSession(try OpenedProject.open(url, folders: folders))
            #expect(session.wholeText.contains("BEFOREFULL"))
        }
        try session.type(" " + String(repeating: "WHILEFULL ", count: 400_000))
        await session.flush()
        #expect(!session.isSafe && session.trouble == [.journalStopped])
        try drive.makeRoom()
        try session.type(" ROOM")
        await session.flush()
        #expect(session.isSafe && session.trouble.isEmpty)
        letGo()
        session = ProjectSession(try OpenedProject.open(url, folders: folders))
        #expect(session.wholeText.contains("BEFOREFULL") && session.wholeText.contains("ROOM"))
        await session.close()
    }
}

/// A small disk image of its own.
final class TestDrive {
    private(set) var url: URL
    private let image: URL

    init(in folder: URL, system: String) throws {
        let name = "Test \(UUID().uuidString.prefix(6))"
        image = folder.appending(path: "\(name).dmg")
        url = URL(filePath: "/Volumes/\(name)", directoryHint: .isDirectory)
        try Self.run(["create", "-size", system.contains("FAT32") ? "40m" : "24m", "-fs", system, "-volname", name, image.path])
        try connect()
    }
    deinit { try? disconnect(); try? FileManager.default.removeItem(at: image) }
    func connect() throws { try Self.run(["attach", "-nobrowse", "-noautoopen", image.path]) }
    func disconnect() throws { try Self.run(["detach", "-force", url.path]) }
    func fill() throws {
        let filler = url.appending(path: "filler")
        FileManager.default.createFile(atPath: filler.path, contents: nil)
        let file = try FileHandle(forWritingTo: filler)
        for size in [1 << 20, 1 << 12, 1] { while (try? file.write(contentsOf: Data(count: size))) != nil {} }
        try? file.close()
    }
    func makeRoom() throws { try FileManager.default.removeItem(at: url.appending(path: "filler")) }
    func rename() throws {
        let name = "T\(UUID().uuidString.prefix(6))"
        try Self.run(["rename", url.path, name], with: "/usr/sbin/diskutil")
        url = URL(filePath: "/Volumes/\(name)", directoryHint: .isDirectory)
    }
    private static func run(_ arguments: [String], with tool: String = "/usr/bin/hdiutil") throws {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        if process.terminationStatus != 0 { throw CocoaError(.fileWriteUnknown) }
    }
}
