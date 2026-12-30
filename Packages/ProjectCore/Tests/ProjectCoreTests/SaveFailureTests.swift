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

    private static func process(_ arguments: [String]) throws -> Process {
        let process = Process()
        process.executableURL = try helper()
        process.arguments = arguments
        return process
    }

    @Test("Killed at every step, the file is complete and the next save works", arguments: ["swap", "move"])
    func killedAtEveryStep(_ way: String) throws {
        var deaths = 0
        var sawOld = false, sawNew = false
        for step in 0..<500 {
            let setup = try SaveFailureTests.Setup()
            let new = setup.folder.file("New")
            var other = ProjectPackage(project: setup.new)
            try other.save(to: new)

            let process = try Self.process(["at", "\(step)", way, setup.file.path, new.path])
            try process.run()
            process.waitUntilExit()
            if process.terminationReason == .exit {
                #expect(process.terminationStatus == 0)
                try setup.check(isNew: true, "not killed")
                break
            }
            #expect(process.terminationStatus == SIGKILL)
            deaths += 1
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
    }

    @Test("Killed at a random moment, again and again, the file is always complete", arguments: ["swap", "move"])
    func killedAtRandom(_ way: String) throws {
        let setup = try SaveFailureTests.Setup()
        let new = setup.folder.file("New"), old = setup.folder.file("Old")
        var first = ProjectPackage(project: setup.old), second = ProjectPackage(project: setup.new)
        try first.save(to: old)
        try second.save(to: new)
        var random = RepeatableGenerator(seed: 12)
        for round in 0..<60 {
            let process = try Self.process(["loop", way, setup.file.path, new.path, old.path])
            let output = Pipe()
            process.standardOutput = output
            try process.run()
            #expect(output.fileHandleForReading.availableData == Data("ready\n".utf8))
            usleep(UInt32.random(in: 0..<120_000, using: &random))
            kill(process.processIdentifier, SIGKILL)
            process.waitUntilExit()
            #expect(process.terminationReason == .uncaughtSignal, "round \(round)")
            try setup.check(isNew: nil, "round \(round)")
        }
    }
}
