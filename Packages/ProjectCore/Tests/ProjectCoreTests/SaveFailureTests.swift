import Foundation
import ProjectFile
import ProjectModel
import Testing

/// Whatever interrupts a save, the file is afterwards either the old one or the new one, complete.
@Suite("Interrupted saves")
struct SaveFailureTests {
    struct Interruption: Error {}

    static func options(swap: Bool) -> SaveOptions {
        var options = SaveOptions()
        options.usesSwap = swap
        return options
    }

    struct Setup {
        let folder: TemporaryFolder
        let file: URL
        let old: Project
        let new: Project

        init() throws {
            folder = try TemporaryFolder()
            file = folder.file("Novel")
            var ids = IdentityMaker.repeatable(31)
            var package = ProjectPackage(project: try Samples.memoir())
            _ = try package.addPicture(smallPicture(1), fileExtension: "png")
            package.keepVersion(named: "Before", at: Date(timeIntervalSince1970: 0), ids: &ids)
            try package.save(to: file)
            old = package.project
            var changed = old
            changed.title = "A Year of Better Bread"
            for section in old.outline.all { try changed.type("New words. ", replacing: 0..<0, in: section, ids: &ids) }
            try changed.addSection(role: .chapter, title: "February", ids: &ids)
            // The first pin of a book, so the new file has a part that the old one doesn't.
            changed.addPin(.note("Ask about the oven"), at: PinPlace(x: 20, y: 20), belongingTo: [.section(old.outline.all[0])], ids: &ids)
            new = changed
        }

        /// What the author finds when they open the file again.
        func check(isNew: Bool?, _ comment: String) throws {
            let opened = try ProjectPackage.open(file)
            #expect(opened.notices == [], "\(comment)")
            #expect(opened.access == .editable, "\(comment)")
            switch isNew {
            case true?: #expect(opened.project == new, "\(comment)")
            case false?: #expect(opened.project == old, "\(comment)")
            case nil: #expect(opened.project == new || opened.project == old, "\(comment)")
            }
            #expect(opened.versions().versions.count == 1, "\(comment)")
            #expect(opened.versions().notices == [], "\(comment)")
        }

        func leftovers() throws -> [String] {
            try FileManager.default.contentsOfDirectory(atPath: folder.url.path).filter { $0.hasPrefix(".") }
        }
    }

    /// Every step a save passes, in order.
    private static func steps(swap: Bool) throws -> [SaveStep] {
        let setup = try Setup()
        var package = try ProjectPackage.open(setup.file)
        package.project = setup.new
        var steps: [SaveStep] = []
        try package.save(options: options(swap: swap)) { steps.append($0) }
        return steps
    }

    @Test("An error at any step leaves a complete file, and the next save works", arguments: [true, false])
    func errorAtEveryStep(swap: Bool) throws {
        let steps = try Self.steps(swap: swap)
        #expect(steps.count > 15)
        #expect(steps.contains(.movedAside) == !swap)
        for (index, step) in steps.enumerated() {
            let setup = try Setup()
            var package = try ProjectPackage.open(setup.file)
            package.project = setup.new
            var passed = 0
            #expect(throws: Interruption.self) {
                try package.save(options: Self.options(swap: swap)) { _ in
                    defer { passed += 1 }
                    if passed == index { throw Interruption() }
                }
            }
            try setup.check(isNew: step == .replaced, "error at \(step)")
            #expect(try setup.leftovers() == [], "error at \(step)")
            #expect(package.project == setup.new)
            try package.save(options: Self.options(swap: swap))
            try setup.check(isNew: true, "saving again after an error at \(step)")
        }
    }

    @Test("A copy that does not read back the same never replaces the old file")
    func damagedCopy() throws {
        let picture = try #require(AssetName(data: smallPicture(2), fileExtension: "png"))
        for damage in ["sections/", "project.json", "manifest.json", "assets/\(picture)", "versions/"] {
            let setup = try Setup()
            var package = try ProjectPackage.open(setup.file)
            package.project = setup.new
            _ = try package.addPicture(smallPicture(2), fileExtension: "png")
            var options = SaveOptions()
            // Changes one bit, the way a failing disk would: without telling anyone.
            options.inspectCopy = { copy in
                let names = try FileManager.default.subpathsOfDirectory(atPath: copy.path).sorted()
                let target = try #require(names.last { $0.hasPrefix(damage) && $0.contains(".") })
                let url = copy.appending(path: target)
                var data = try Data(contentsOf: url)
                data[data.count / 2] ^= 0x01
                try data.write(to: url)
            }
            #expect(throws: PackageError.self, "\(damage)") { try package.save(options: options) }
            try setup.check(isNew: false, "damaged \(damage)")
        }
    }

    @Test("A full disk or a locked folder is an error, not a lost file")
    func cannotWrite() throws {
        let setup = try Setup()
        var package = try ProjectPackage.open(setup.file)
        package.project = setup.new
        let home = setup.folder.url.path
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: home)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: home) }
        #expect(throws: (any Error).self) { try package.save() }
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: home)
        try setup.check(isNew: false, "locked folder")
    }

    @Test("A file changed by someone else during the save is not overwritten, not even at the last moment", arguments: [true, false])
    func changedDuringSave(swap: Bool) throws {
        for moment in [SaveStep.staged, .sealed, .validated] {
            let setup = try Setup()
            var mine = try ProjectPackage.open(setup.file)
            mine.project = setup.new
            #expect(throws: PackageError.changedOnDisk, "at \(moment)") {
                try mine.save(options: Self.options(swap: swap)) { step in
                    guard step == moment else { return }
                    var theirs = try ProjectPackage.open(setup.file)
                    theirs.project.title = "Theirs"
                    try theirs.save()
                }
            }
            #expect(try ProjectPackage.open(setup.file).project.title == "Theirs", "at \(moment)")
            #expect(try setup.leftovers() == [], "at \(moment)")
        }
    }
}

/// A separate process is killed outright, so nothing in it gets to clean up.
@Suite("Crashes in the middle of a save")
struct SaveCrashTests {
    /// The app runs in a sandbox and may touch the project the author chose, but nothing beside it.
    /// Everything proven about crashes has to hold there too.
    enum Confinement: CaseIterable { case none, sandbox }

    /// The helper as a sandboxed app, signed for this Mac only.
    private static let sandboxedHelper = Result { () -> URL in
        let files = FileManager.default
        let app = files.temporaryDirectory.appending(path: "sandboxed-helper-\(UUID().uuidString)/Helper.app")
        let binaries = app.appending(path: "Contents/MacOS")
        try files.createDirectory(at: binaries, withIntermediateDirectories: true)
        let binary = binaries.appending(path: "SaveCrashHelper")
        try files.copyItem(at: helper(), to: binary)
        let info: [String: Any] = [
            "CFBundleIdentifier": "test.save-crash-helper", "CFBundleExecutable": "SaveCrashHelper",
            "CFBundleName": "SaveCrashHelper", "CFBundlePackageType": "APPL", "CFBundleVersion": "1",
        ]
        let rights: [String: Any] = [
            "com.apple.security.app-sandbox": true, "com.apple.security.files.user-selected.read-write": true,
        ]
        let entitlements = app.deletingLastPathComponent().appending(path: "Helper.entitlements")
        for (list, url) in [(info, app.appending(path: "Contents/Info.plist")), (rights, entitlements)] {
            try PropertyListSerialization.data(fromPropertyList: list, format: .xml, options: 0).write(to: url)
        }
        let sign = Process()
        sign.executableURL = URL(filePath: "/usr/bin/codesign")
        sign.arguments = ["--force", "--sign", "-", "--entitlements", entitlements.path, app.path]
        try sign.run()
        sign.waitUntilExit()
        guard sign.terminationStatus == 0 else { throw CocoaError(.executableLoad) }
        return binary
    }

    private static func helper() throws -> URL {
        final class Marker {}
        var folder = Bundle(for: Marker.self).bundleURL
        for _ in 0..<6 {
            let candidate = folder.appending(path: "SaveCrashHelper")
            if FileManager.default.isExecutableFile(atPath: candidate.path) { return candidate }
            folder = folder.deletingLastPathComponent()
        }
        throw CocoaError(.fileNoSuchFile)
    }

    /// The sandboxed helper's own folder, where a save may leave the finished file on its way.
    private static let safeFolder = Result { () -> URL in
        let process = Process(), output = Pipe()
        process.executableURL = try sandboxedHelper.get()
        process.arguments = ["safe-folder"]
        process.standardOutput = output
        try process.run()
        let path = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return URL(filePath: path, directoryHint: .isDirectory)
    }

    /// What the app does when a project's file is not at its address: looks for a save that was on its way.
    /// Only the sandboxed way without an exchange ever needs it.
    private static func bringBack(
        _ setup: SaveFailureTests.Setup, _ way: String, _ confinement: Confinement, _ name: String
    ) throws -> Bool {
        guard confinement == .sandbox, way == "move" else { return false }
        let folder = try safeFolder.get().deletingLastPathComponent().appending(path: name, directoryHint: .isDirectory)
        defer { ProjectPackage.forgetInterruptedSave(of: setup.old.id, in: folder) }
        if FileManager.default.fileExists(atPath: setup.file.path) { return false }
        let copy = try #require(ProjectPackage.interruptedSave(of: setup.old.id, in: folder), "No complete file anywhere")
        try FileManager.default.copyItem(at: copy, to: setup.file)
        return true
    }

    private static func process(
        _ arguments: [String], files: [URL], in confinement: Confinement, safeFolder name: String = "unused"
    ) throws -> Process {
        let process = Process()
        process.environment = ProcessInfo.processInfo.environment.merging(["SAFE_FOLDER_NAME": name]) { _, new in new }
        switch confinement {
        case .none:
            process.executableURL = try helper()
            process.arguments = arguments + files.map(\.path)
        case .sandbox:
            process.executableURL = try sandboxedHelper.get()
            process.arguments = try arguments + files.map { "bookmark:\(try $0.bookmarkData().base64EncodedString())" }
        }
        return process
    }

    @Test("A sandboxed app can only touch the project it was given")
    func sandboxIsReal() throws {
        let setup = try SaveFailureTests.Setup()
        let process = try Self.process(["at", "999", "swap"], files: [setup.file, setup.file], in: .sandbox)
        // By path alone, without the access a bookmark carries.
        process.arguments = ["at", "999", "swap", setup.file.path, setup.file.path]
        process.standardError = Pipe()
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationReason == .exit)
        #expect(process.terminationStatus == 2)
    }

    @Test(
        "Killed at every step, the file is complete and the next save works",
        arguments: ["swap", "move"], Confinement.allCases
    )
    func killedAtEveryStep(_ way: String, _ confinement: Confinement) throws {
        let name = "every-step-\(UUID().uuidString)"
        var deaths = 0
        var sawOld = false, sawNew = false, broughtBack = 0
        for step in 0..<500 {
            let setup = try SaveFailureTests.Setup()
            let new = setup.folder.file("New")
            var other = ProjectPackage(project: setup.new)
            try other.save(to: new)

            let process = try Self.process(["at", "\(step)", way], files: [setup.file, new], in: confinement, safeFolder: name)
            try process.run()
            process.waitUntilExit()
            if process.terminationReason == .exit {
                #expect(process.terminationStatus == 0)
                try setup.check(isNew: true, "not killed")
                break
            }
            #expect(process.terminationStatus == SIGKILL)
            deaths += 1
            if try Self.bringBack(setup, way, confinement, name) { broughtBack += 1 }
            try setup.check(isNew: nil, "killed at step \(step)")
            var opened = try ProjectPackage.open(setup.file)
            if opened.project == setup.new { sawNew = true } else { sawOld = true }
            #expect(!(sawNew && opened.project == setup.old), "an earlier step had already replaced the file")
            opened.project = setup.new
            try opened.save()
            try setup.check(isNew: true, "saving after being killed at step \(step)")
            #expect(try setup.leftovers() == [], "killed at step \(step)")
        }
        #expect(deaths > 15)
        #expect(sawOld && sawNew)
        // The one moment without a file at the address was really tried.
        #expect(broughtBack == (confinement == .sandbox && way == "move" ? 1 : 0))
    }

    @Test(
        "Killed at a random moment, again and again, the file is always complete",
        arguments: ["swap", "move"], Confinement.allCases
    )
    func killedAtRandom(_ way: String, _ confinement: Confinement) throws {
        let setup = try SaveFailureTests.Setup()
        let new = setup.folder.file("New"), old = setup.folder.file("Old")
        var first = ProjectPackage(project: setup.old), second = ProjectPackage(project: setup.new)
        try first.save(to: old)
        try second.save(to: new)
        var random = RepeatableGenerator(seed: 12)
        let name = "random-\(UUID().uuidString)"
        for round in 0..<60 {
            // Bookmarks again each time: they point at the file that is there now.
            let process = try Self.process(["loop", way], files: [setup.file, new, old], in: confinement, safeFolder: name)
            let output = Pipe()
            process.standardOutput = output
            try process.run()
            #expect(output.fileHandleForReading.availableData == Data("ready\n".utf8))
            usleep(UInt32.random(in: 0..<120_000, using: &random))
            kill(process.processIdentifier, SIGKILL)
            process.waitUntilExit()
            #expect(process.terminationReason == .uncaughtSignal, "round \(round)")
            _ = try Self.bringBack(setup, way, confinement, name)
            try setup.check(isNew: nil, "round \(round)")
        }
    }
}
