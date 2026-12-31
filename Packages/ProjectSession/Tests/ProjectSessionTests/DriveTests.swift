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
    let url: URL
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
    private static func run(_ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/hdiutil")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        if process.terminationStatus != 0 { throw CocoaError(.fileWriteUnknown) }
    }
}
