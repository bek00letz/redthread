import Darwin
import Foundation
import ProjectModel

/// Remembers, on this Mac only, what changed since the last save, so a crash costs seconds of writing.
///
/// The app gives each project its own folder outside the project. Every record holds the full text of
/// the parts that changed, is written to the end of one file, and carries its own fingerprint. A record
/// cut short by a crash is recognised and ignored; the ones before it still count.
public struct RecoveryJournal: Sendable {
    public enum Recovery: Sendable {
        /// Everything in the journal is already in the file.
        case nothing
        /// The file is the one the journal was kept for. This is it with the unsaved changes.
        case unsavedChanges(ProjectPackage)
        /// The file changed since, so the two must not be mixed. This is the journal's side,
        /// to be shown next to the file. The file is untouched.
        case separateCopy(Project)
    }

    private struct Record {
        var base: String?
        /// Nil means the part was deleted.
        var parts: [String: JSON?]

        var json: JSON {
            var fields = FieldWriter()
            fields.set("base", text: base.map { ExactString($0) })
            fields.set("parts", .array(parts.keys.sorted().map { path in
                var part = FieldWriter()
                part.set("path", .string(ExactString(path)))
                part.set("content", parts[path] ?? nil)
                return part.finish(JSONObject())
            }))
            return fields.finish(JSONObject())
        }

        init(base: String?, parts: [String: JSON?]) {
            self.base = base
            self.parts = parts
        }

        init(json: JSON) throws {
            var fields = try FieldReader(json, place: "journal")
            base = try fields.text("base")?.string
            parts = [:]
            for value in try fields.values("parts") {
                var part = try FieldReader(value, place: "journal.parts")
                let path = try part.requiredText("path").string
                parts.updateValue(part.value("content"), forKey: path)
            }
        }
    }

    public let folder: URL
    /// Above this many bytes the records are folded into one.
    package var foldingSize = 4 << 20
    private var last: Project?
    private var base: String?
    /// Everything recorded since `base`, folded.
    private var merged: [String: JSON?] = [:]
    /// Length of the file up to its last complete record.
    private var length = 0

    private var file: URL { folder.appending(path: "journal") }
    private var pictures: URL { folder.appending(path: "pictures", directoryHint: .isDirectory) }

    /// Opens the journal in a folder, creating it if needed. Existing records are read, not erased.
    public init(folder: URL) throws {
        self.folder = folder
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        guard let data = try? Data(contentsOf: file) else { return }
        let (records, length) = Self.records(in: data)
        self.length = length
        for record in records {
            if record.base != base { merged = [:] }
            base = record.base
            merged.merge(record.parts) { _, new in new }
        }
    }

    /// Starts afresh from a package that was just opened or saved, and matches its file.
    public mutating func reset(to package: ProjectPackage) throws {
        try clear()
        base = package.savedState
        // A project that was never saved has to be recorded in full.
        last = package.savedState == nil ? nil : package.project
    }

    private mutating func clear() throws {
        let empty = folder.appending(path: "journal.new")
        try? FileManager.default.removeItem(at: empty)
        try Disk.write(Data(), to: empty)
        try Disk.move(empty, to: file)
        try Disk.flush(folder)
        try? FileManager.default.removeItem(at: pictures)
        length = 0
        merged = [:]
    }

    /// Records what changed since the last record. Cheap when little did.
    public mutating func record(_ package: ProjectPackage) throws {
        if base != package.savedState {
            // Nobody said what the file held, so everything is recorded, not only the latest change.
            try clear()
            base = package.savedState
            last = nil
        }
        let project = package.project
        var changed: [String: JSON?] = [:]
        for (id, section) in project.sections where last?.sections[id] != section {
            changed.updateValue(section.json, forKey: PartPath.section(id))
        }
        if let last {
            for id in last.sections.keys where project.sections[id] == nil {
                changed.updateValue(nil, forKey: PartPath.section(id))
            }
        }
        let others: [(String, (Project) -> JSON)] = [
            (PartPath.project, ProjectParts.projectPart), (PartPath.story, ProjectParts.storyPart),
            (PartPath.decisions, ProjectParts.decisionsPart),
        ]
        for (path, part) in others {
            let new = part(project)
            if last.map(part) != new { changed.updateValue(new, forKey: path) }
        }
        if changed.isEmpty { return }

        for (name, data) in package.unsavedPictures {
            let url = pictures.appending(path: name.description)
            if FileManager.default.fileExists(atPath: url.path) { continue }
            try FileManager.default.createDirectory(at: pictures, withIntermediateDirectories: true)
            let partial = pictures.appending(path: "\(name).new")
            try? FileManager.default.removeItem(at: partial)
            try Disk.write(data, to: partial)
            try Disk.move(partial, to: url)
        }

        merged.merge(changed) { _, new in new }
        let record = Self.encode(Record(base: base, parts: changed))
        if length + record.count > foldingSize {
            let whole = Self.encode(Record(base: base, parts: merged))
            let folded = folder.appending(path: "journal.new")
            try? FileManager.default.removeItem(at: folded)
            try Disk.write(whole, to: folded)
            try Disk.move(folded, to: file)
            try Disk.flush(folder)
            length = whole.count
            // One long project must not be folded again on every keystroke.
            foldingSize = max(foldingSize, whole.count * 2)
        } else {
            try append(record)
        }
        last = project
    }

    private mutating func append(_ record: Data) throws {
        let handle = open(file.path, O_WRONLY | O_CREAT | O_CLOEXEC, 0o600)
        guard handle >= 0 else { throw Disk.failure(file) }
        defer { close(handle) }
        // Anything after the last complete record was cut short by a crash.
        guard ftruncate(handle, off_t(length)) == 0, lseek(handle, 0, SEEK_END) >= 0 else { throw Disk.failure(file) }
        try Disk.write(record, to: handle, file)
        guard fsync(handle) == 0 else { throw Disk.failure(file) }
        length += record.count
    }

    /// What to do with the journal now that a file was opened. Changes nothing on disk.
    public func recover(for package: ProjectPackage) -> Recovery {
        guard !merged.isEmpty else { return .nothing }
        var parts = ProjectParts.encode(package.project)
        for (path, json) in merged { parts[path] = json }
        let (project, _) = ProjectParts.decode(parts.mapValues { .success($0) }, fallbackID: package.project.id)
        if project == package.project { return .nothing }
        guard base == package.savedState, package.access == .editable else { return .separateCopy(project) }
        var recovered = package
        recovered.project = project
        recovered.restoreUnsavedPictures(storedPictures())
        return .unsavedChanges(recovered)
    }

    /// A project that was never saved, if the journal holds one.
    public func recoverUnsaved() -> ProjectPackage? {
        guard base == nil, let json = merged[PartPath.project], json != nil else { return nil }
        let parts = merged.compactMapValues { $0 }.mapValues { Result<JSON, any Error>.success($0) }
        let (project, notices) = ProjectParts.decode(parts, fallbackID: ProjectID(UUID()))
        guard !notices.contains(where: { $0.path == PartPath.project }) else { return nil }
        var package = ProjectPackage(project: project)
        package.restoreUnsavedPictures(storedPictures())
        return package
    }

    private func storedPictures() -> [AssetName: Data] {
        var found: [AssetName: Data] = [:]
        for name in (try? FileManager.default.contentsOfDirectory(atPath: pictures.path)) ?? [] {
            guard let asset = AssetName(name), let data = try? Data(contentsOf: pictures.appending(path: name)),
                  fingerprint(data) == asset.fingerprint
            else { continue }
            found[asset] = data
        }
        return found
    }

    // MARK: Records

    /// A record is one line with its fingerprint and length, then its content.
    private static func encode(_ record: Record) -> Data {
        let content = record.json.data
        return Data("\(fingerprint(content)) \(content.count)\n".utf8) + content
    }

    private static func records(in data: Data) -> (records: [Record], length: Int) {
        var records: [Record] = []
        var position = data.startIndex
        while position < data.endIndex {
            guard let lineEnd = data[position...].firstIndex(of: 0x0A) else { break }
            let line = String(decoding: data[position..<lineEnd], as: UTF8.self).split(separator: " ")
            guard line.count == 2, let count = Int(line[1]), count >= 0, count <= data.endIndex - lineEnd - 1 else { break }
            let content = Data(data[(lineEnd + 1)..<(lineEnd + 1 + count)])
            guard fingerprint(content) == line[0], let json = try? JSON(data: content),
                  let record = try? Record(json: json)
            else { break }
            records.append(record)
            position = lineEnd + 1 + count
        }
        return (records, position - data.startIndex)
    }
}
