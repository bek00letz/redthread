import Foundation
import ProjectFile
import ProjectModel
import Testing

@Suite("The project file")
struct PackageTests {
    let folder: TemporaryFolder
    let file: URL
    var package: ProjectPackage
    var ids = IdentityMaker.repeatable(21)

    init() throws {
        folder = try TemporaryFolder()
        file = folder.file("Novel")
        package = ProjectPackage(project: try Samples.essays())
        try package.save(to: file)
    }

    private func path(_ path: String) -> URL { file.appending(path: path) }

    private func rewrite(_ path: String, _ change: (inout JSONObject) -> Void) throws {
        guard case .object(var object) = try JSON(data: Data(contentsOf: self.path(path))) else { return }
        change(&object)
        try JSON.object(object).data.write(to: self.path(path))
    }

    /// Lists the files as they are now, the way whatever wrote them would have done.
    private func listAgain() throws {
        var manifest = try Manifest(json: JSON(data: Data(contentsOf: path("manifest.json"))))
        for name in manifest.files.keys {
            let data = try Data(contentsOf: path(name))
            manifest.files[name]?.bytes = data.count
            manifest.files[name]?.fingerprint = sha256(data)
        }
        try manifest.json.data.write(to: path("manifest.json"))
    }

    private func onlySection() throws -> String { "sections/\(try #require(package.project.sections.keys.first)).json" }

    @Test("Opening and saving without changes writes the same bytes")
    func unchangedBytes() throws {
        let before = try contents()
        var opened = try ProjectPackage.open(file)
        try opened.save()
        #expect(try contents() == before)
        #expect(before.keys.contains("manifest.json"))
    }

    private func contents() throws -> [String: Data] {
        var found: [String: Data] = [:]
        for name in try FileManager.default.subpathsOfDirectory(atPath: file.path) {
            if let data = FileManager.default.contents(atPath: path(name).path) { found[name] = data }
        }
        return found
    }

    @Test("Data and files from a newer version survive many saves, in every place they can be")
    func unknownData() throws {
        let extra: JSON = .object(JSONObject(uncheckedMembers: [
            .init(key: "é", value: .number("12345678901234567890.10")),
            .init(key: "e\u{301}", value: .array([.null, .bool(false), "🦦", .object(JSONObject())])),
        ]))
        let section = try onlySection()
        for name in ["project.json", "story.json", "decisions.json", "manifest.json"] {
            try rewrite(name) { $0["future"] = extra }
        }
        try rewrite(section) { object in
            object["future"] = extra
            guard case .array(var blocks)? = object["opening"], case .object(var block) = blocks[0],
                  case .array(var content)? = block["content"], case .object(var run) = content[0]
            else { return }
            run["future"] = extra
            content[0] = .object(run)
            content.append(.object(JSONObject(uncheckedMembers: [.init(key: "element", value: "map"), .init(key: "scale", value: .number("1.0"))])))
            block["future"] = extra
            block["content"] = .array(content)
            blocks[0] = .object(block)
            object["opening"] = .array(blocks)
        }
        try FileManager.default.createDirectory(at: path("plans/late"), withIntermediateDirectories: true)
        try Data("anything".utf8).write(to: path("plans/late/one.bin"))
        try Data("{\"cards\": 3}".utf8).write(to: path("plans.json"))
        try FileManager.default.createSymbolicLink(atPath: path("link").path, withDestinationPath: "plans.json")
        try FileManager.default.createDirectory(at: path("empty"), withIntermediateDirectories: true)
        try listAgain()
        let sectionBytes = try JSON(data: Data(contentsOf: path(section)))

        for round in 0..<3 {
            var opened = try ProjectPackage.open(file)
            #expect(opened.access == .editable)
            opened.project.title = ExactString("Round \(round)")
            try opened.save()
        }
        for name in ["project.json", "story.json", "decisions.json", "manifest.json", section] {
            guard case .object(let object) = try JSON(data: Data(contentsOf: path(name))) else { continue }
            #expect(object["future"] == extra, "\(name)")
        }
        #expect(try JSON(data: Data(contentsOf: path(section))) == sectionBytes)
        #expect(try Data(contentsOf: path("plans/late/one.bin")) == Data("anything".utf8))
        #expect(try Data(contentsOf: path("plans.json")) == Data("{\"cards\": 3}".utf8))
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: path("link").path) == "plans.json")
        #expect(FileManager.default.fileExists(atPath: path("empty").path))
    }

    @Test("A newer major version opens for reading only and is never written")
    func newerMajor() throws {
        try rewrite("manifest.json") { $0["format"] = .object(JSONObject(uncheckedMembers: [
            .init(key: "major", value: .number("2")), .init(key: "minor", value: .number("0")),
        ])) }
        let before = try contents()
        var opened = try ProjectPackage.open(file)
        #expect(opened.access == .readOnly(.newerFormat(FormatVersion(major: 2, minor: 0))))
        #expect(opened.project == package.project)
        #expect(throws: PackageError.readOnly) { try opened.save() }
        #expect(throws: PackageError.readOnly) { try opened.save(to: folder.file("Copy")) }
        #expect(try contents() == before)
    }

    @Test("A newer minor version stays editable and keeps its number")
    func newerMinor() throws {
        try rewrite("manifest.json") { $0["format"] = .object(JSONObject(uncheckedMembers: [
            .init(key: "major", value: .number("1")), .init(key: "minor", value: .number("7")),
        ])) }
        var opened = try ProjectPackage.open(file)
        #expect(opened.access == .editable)
        try opened.save()
        #expect(try ProjectPackage.open(file).format == FormatVersion(major: 1, minor: 7))
    }

    @Test("Without a readable manifest or project file, nothing can be overwritten", arguments: ["manifest.json", "project.json"])
    func unreadableCore(_ name: String) throws {
        try Data("{ \"half\": ".utf8).write(to: path(name))
        let before = try contents()
        var opened = try ProjectPackage.open(file)
        #expect(opened.access != .editable)
        #expect(opened.notices.contains { $0.kind == .damaged && $0.path == name })
        // The words are still there to read and copy.
        #expect(opened.project.sections.values.map(\.plainText) == package.project.sections.values.map(\.plainText))
        #expect(throws: PackageError.readOnly) { try opened.save() }
        #expect(try contents() == before)
    }

    @Test("A damaged section is reported and its bytes kept, through saves and even when it is replaced")
    mutating func damagedSection() throws {
        let section = try onlySection()
        let whole = package.project
        var other = package
        other.keepVersion(named: "Safe", at: Date(timeIntervalSince1970: 1), ids: &ids)
        try other.save()
        var broken = try Data(contentsOf: path(section))
        broken[broken.count / 2] = 0xFF
        try broken.write(to: path(section))

        var opened = try ProjectPackage.open(file)
        #expect(opened.access == .editable)
        #expect(opened.notices.contains { $0.kind == .damaged && $0.path == section })
        #expect(opened.project.outline == whole.outline)
        opened.project.title = "Still saving"
        try opened.save()
        #expect(try Data(contentsOf: path(section)) == broken)
        #expect(try ProjectPackage.open(file).notices.contains { $0.kind == .damaged })

        // Bringing the section back from a version must not erase the damaged original.
        let version = try #require(opened.versions().versions.first)
        let notices = try opened.restore(version, named: "Before restoring", at: Date(timeIntervalSince1970: 2), ids: &ids)
        #expect(notices == [])
        try opened.save()
        let again = try ProjectPackage.open(file)
        #expect(again.project == whole)
        let aside = again.notices.filter { $0.kind == .setAside }
        #expect(aside.count == 1)
        #expect(try Data(contentsOf: path(try #require(aside.first).path)) == broken)
        #expect(!again.notices.contains { $0.kind == .damaged })
    }

    @Test("Damaged story or decisions are set aside, not overwritten", arguments: ["story.json", "decisions.json"])
    func damagedStory(_ name: String) throws {
        let broken = Data("[1, 2".utf8)
        try broken.write(to: path(name))
        var opened = try ProjectPackage.open(file)
        #expect(opened.notices.contains { $0.kind == .damaged && $0.path == name })
        for _ in 0..<3 { try opened.save() }
        let aside = try ProjectPackage.open(file).notices.filter { $0.kind == .setAside }
        #expect(aside.count == 1)
        #expect(try Data(contentsOf: path(try #require(aside.first).path)) == broken)
    }

    @Test("Missing files are reported, not forgotten")
    func missingFiles() throws {
        let section = try onlySection()
        try FileManager.default.removeItem(at: path(section))
        var opened = try ProjectPackage.open(file)
        for _ in 0..<2 {
            #expect(opened.notices.contains { $0.kind == .missing && $0.path == section })
            #expect(opened.project.outline.all.count == 1)
            try opened.save()
            opened = try ProjectPackage.open(file)
        }
    }

    @Test("A section the outline forgot is shown under Not placed")
    func forgottenSection() throws {
        try rewrite("project.json") { $0["outline"] = nil }
        let opened = try ProjectPackage.open(file)
        #expect(opened.project.sections == package.project.sections)
        #expect(opened.project.outline[.unplaced].count == 1)
        #expect(opened.notices.contains { $0.kind == .notInOutline })
        #expect(opened.notices.contains { $0.kind == .notAsListed && $0.path == "project.json" })
    }

    @Test("Repeated identities in a mixed-up file are repaired the same way every time, and no words go")
    func repeatedIdentities() throws {
        var project = try Samples.novel()
        let chapters = project.sections.values.filter { $0.header.role == .chapter }.sorted { $0.id.description < $1.id.description }
        // Two chapters claiming the same scenes, as after a sync service mixed two saves.
        let stolen = ProjectSection(header: chapters[1].header, opening: chapters[0].opening, scenes: chapters[0].scenes)
        project.sections[chapters[1].id] = stolen
        #expect(project.problems() != [])
        let (first, notices) = try project.throughFiles()
        let (second, _) = try project.throughFiles()
        #expect(first == second)
        #expect(first.problems() == [])
        #expect(notices.contains { $0.kind == .repeatedIdentity })
        #expect(first.sections[chapters[1].id]?.plainText == stolen.plainText)
        #expect(first.sections[chapters[1].id]?.scenes.map(\.title) == stolen.scenes.map(\.title))
    }

    @Test("A file changed since it was opened is never overwritten")
    func changedOnDisk() throws {
        var mine = try ProjectPackage.open(file), theirs = try ProjectPackage.open(file)
        theirs.project.title = "Theirs"
        try theirs.save()
        mine.project.title = "Mine"
        #expect(throws: PackageError.changedOnDisk) { try mine.save() }
        #expect(try ProjectPackage.open(file).project.title == "Theirs")

        // Also when only one part arrived and the manifest did not.
        var opened = try ProjectPackage.open(file)
        try rewrite(try onlySection()) { $0["title"] = "From another Mac" }
        #expect(throws: PackageError.changedOnDisk) { try opened.save() }

        // And when the file is gone.
        try FileManager.default.removeItem(at: file)
        #expect(throws: PackageError.fileIsGone) { try opened.save() }
        opened.detach()
        try opened.save(to: file)
        #expect(try ProjectPackage.open(file).project == opened.project)
    }

    @Test("Something else at the address is only replaced when the author agrees")
    func somethingElse() throws {
        var other = ProjectPackage(project: try Samples.verse())
        #expect(throws: PackageError.somethingElseIsThere) { try other.save(to: file) }
        #expect(try ProjectPackage.open(file).project == package.project)
        try other.save(to: file, options: SaveOptions(replacesSomethingElse: true))
        #expect(try ProjectPackage.open(file).project == other.project)
    }

    @Test("Saving elsewhere brings pictures, versions and unknown files, and leaves the first file alone")
    mutating func saveElsewhere() throws {
        var opened = try ProjectPackage.open(file)
        let data = smallPicture(5)
        let name = try opened.addPicture(data, fileExtension: "PNG")
        opened.keepVersion(named: "One", at: Date(timeIntervalSince1970: 9), ids: &ids)
        try opened.save()
        try Data("later".utf8).write(to: path("later.bin"))
        let before = try contents()
        opened = try ProjectPackage.open(file)
        opened.project.title = "Copy"
        let copy = folder.file("Copy")
        try opened.save(to: copy)
        #expect(try contents() == before)
        let read = try ProjectPackage.open(copy)
        #expect(read.project.title == "Copy")
        #expect(try read.picture(name) == data)
        #expect(read.versions().versions.map(\.name) == ["One"])
        #expect(FileManager.default.contents(atPath: copy.appending(path: "later.bin").path) == Data("later".utf8))
        #expect(read.checkPictures() == [])
    }

    @Test("A damaged picture is reported, never blocks saving, and is set aside when the good one is added again")
    mutating func damagedPicture() throws {
        let data = smallPicture(5)
        let name = try package.addPicture(data, fileExtension: "png")
        try package.save()
        let path = "assets/\(name)"
        let broken = Data(data.dropLast(4))
        try broken.write(to: self.path(path))

        var opened = try ProjectPackage.open(file)
        for round in 0..<3 {
            #expect(opened.access == .editable)
            #expect(opened.notices.filter { $0.path == path }.map(\.kind) == [.damaged])
            opened.project.title = ExactString("Round \(round)")
            try opened.save()
            #expect(try Data(contentsOf: self.path(path)) == broken)
            opened = try ProjectPackage.open(file)
        }
        _ = try opened.addPicture(data, fileExtension: "png")
        try opened.save()
        opened = try ProjectPackage.open(file)
        #expect(try opened.picture(name) == data)
        #expect(opened.notices.map(\.kind) == [.setAside])
        #expect(try Data(contentsOf: self.path(try #require(opened.notices.first).path)) == broken)

        // Damage that leaves the size alone is found by the slower check, and mended the same way.
        var flipped = data
        flipped[flipped.count / 2] ^= 0x01
        try flipped.write(to: self.path(path))
        opened = try ProjectPackage.open(file)
        #expect(opened.checkPictures().map(\.path) == [path])
        _ = try opened.addPicture(data, fileExtension: "png")
        try opened.save()
        #expect(try ProjectPackage.open(file).checkPictures() == [])
    }

    @Test("An unknown file that something else changes while the project is open is carried as it is now")
    func unknownFileChanges() throws {
        try Data("one".utf8).write(to: path("plans.json"))
        var opened = try ProjectPackage.open(file)
        try Data("two, longer".utf8).write(to: path("plans.json"))
        opened.project.title = "Changed"
        try opened.save()
        #expect(try Data(contentsOf: path("plans.json")) == Data("two, longer".utf8))
        #expect(try ProjectPackage.open(file).notices == [])
    }

    @Test("Another project waiting under the hidden name is never thrown away")
    func strangerWaiting() throws {
        var other = ProjectPackage(project: try Samples.verse())
        let hidden = folder.url.appending(path: ".\(file.lastPathComponent).previous-other")
        try other.save(to: hidden)
        #expect(try ProjectPackage.open(file).project == package.project)
        #expect(try ProjectPackage.open(hidden).project == other.project)
    }

    @Test("A deleted section's file goes, and only that")
    mutating func deletedSection() throws {
        let extra = try package.project.addSection(role: .essay, title: "Knobs", ids: &ids)
        try package.save()
        #expect(FileManager.default.fileExists(atPath: path("sections/\(extra).json").path))
        try package.project.deleteSection(extra)
        try package.save()
        #expect(!FileManager.default.fileExists(atPath: path("sections/\(extra).json").path))
        #expect(try ProjectPackage.open(file).project == package.project)
    }

    @Test("Finder tags on the file survive a save")
    mutating func finderTags() throws {
        let value = Data("tag".utf8)
        let result = value.withUnsafeBytes { setxattr(file.path, "com.example.tag", $0.baseAddress, $0.count, 0, 0) }
        #expect(result == 0)
        try package.save()
        var buffer = [UInt8](repeating: 0, count: 16)
        let length = getxattr(file.path, "com.example.tag", &buffer, buffer.count, 0, 0)
        #expect(length == value.count)
    }

    @Test("Things that are not projects are refused")
    func notAProject() throws {
        #expect(throws: PackageError.notAProject) { try ProjectPackage.open(folder.file("Nowhere")) }
        let empty = folder.file("Empty")
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        #expect(throws: PackageError.notAProject) { try ProjectPackage.open(empty) }
    }

    @Test("A picture name can never point outside the package")
    func pictureNames() {
        #expect(AssetName("../../\(String(repeating: "a", count: 58)).png") == nil)
        #expect(AssetName("\(String(repeating: "a", count: 64)).p/g") == nil)
        #expect(AssetName("\(String(repeating: "A", count: 64)).png") == nil)
        #expect(AssetName("\(String(repeating: "a", count: 64)).png") != nil)
    }

    @Test("JSON is read strictly", arguments: [
        "", "{", "{\"a\": 1,}", "[01]", "\"\\ud800\"", "\"\\ud800\\u0041\"", "{\"a\": 1, \"a\": 2}", "[1] 2", "\"\n\"", "nul", "[1.]", "-",
        String(repeating: "[", count: 5000),
    ])
    func strictJSON(_ text: String) {
        #expect(throws: JSONError.self) { try JSON(data: Data(text.utf8)) }
    }

    @Test("JSON keeps numbers, order and escapes")
    func exactJSON() throws {
        let text = "{\"z\": 1.10, \"a\": -0, \"big\": 1E+400, \"s\": \"\\ud83e\\udda6\\u0000\\/\"}"
        let json = try JSON(data: Data(text.utf8))
        #expect(String(decoding: json.data, as: UTF8.self) == "{\"z\": 1.10, \"a\": -0, \"big\": 1E+400, \"s\": \"🦦\\u0000/\"}\n")
        #expect(try JSON(data: json.data) == json)
    }
}
