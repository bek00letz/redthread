import Darwin
import Foundation
import ProjectModel

/// Remembers, on this Mac only, what changed since the last save, so a crash costs seconds of writing.
///
/// The app gives each project its own folder outside the project. The first record holds the whole project,
/// so the journal can bring it back whatever happened to the file. Every later one holds the full text of
/// the parts that changed, is written to the end of one file, and carries its own fingerprint. A record
/// cut short by a crash is recognised and ignored; the ones before it still count.
///
/// To use it: open it, `recover`, let the author choose, `reset`, and from then on `record`.
public struct RecoveryJournal: Sendable {
    public enum Recovery: Sendable {
        /// Everything in the journal is already in the file.
        case nothing
        /// The file is the one the journal was kept for. This is it with the unsaved changes.
        case unsavedChanges(ProjectPackage)
        /// The file changed since, so the two must not be mixed. This is the journal's side with its
        /// pictures, as a project that has no file yet. The file is untouched.
        case separateCopy(ProjectPackage)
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

    public enum JournalError: Error, Hashable, Sendable {
        /// The journal holds writing from before a crash. Recover it, then `reset`.
        case holdsEarlierWork
    }

    public let folder: URL
    /// Above this many bytes the records are folded into one.
    package var foldingSize = 4 << 20
    private var last: Project?
    private var lastWriting = WritingHistory()
    private var base: String?
    private var holdsEarlierWork = false
    /// Every part of the project as last recorded. Nil means it was deleted since the first record.
    private var merged: [String: JSON?] = [:]
    /// Length of the file up to its last complete record.
    private var length = 0
    /// The records found when the journal was opened, for telling whether a file is one of its earlier states.
    private var found: [Record] = []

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
        found = records
        for record in records {
            if record.base != base { merged = [:] }
            base = record.base
            merged.merge(record.parts) { _, new in new }
        }
        holdsEarlierWork = !merged.isEmpty
    }

    /// Starts afresh with a package that was just opened, recovered or saved. What the journal held before
    /// is replaced in one step, so a crash here leaves either the old record or the new one.
    public mutating func reset(to package: ProjectPackage) throws {
        try writePictures(package)
        try replaceAll(with: package.parts.mapValues { Optional($0) }, base: package.savedState)
        last = package.project
        lastWriting = package.writing
        holdsEarlierWork = false
        found = []
        let needed = Set(package.unsavedPictures.keys.map(\.description))
        for name in (try? FileManager.default.contentsOfDirectory(atPath: pictures.path)) ?? [] where !needed.contains(name) {
            try? FileManager.default.removeItem(at: pictures.appending(path: name))
        }
    }

    /// Records what changed since the last record. Cheap when little did.
    public mutating func record(_ package: ProjectPackage) throws {
        // Writing on would push out what the author has not been offered yet.
        if holdsEarlierWork { throw JournalError.holdsEarlierWork }
        guard let last, base == package.savedState else { return try reset(to: package) }
        let project = package.project
        var changed: [String: JSON?] = [:]
        for (id, section) in project.sections where last.sections[id] != section {
            changed.updateValue(section.json, forKey: PartPath.section(id))
        }
        for id in last.sections.keys where project.sections[id] == nil {
            changed.updateValue(nil, forKey: PartPath.section(id))
        }
        let others: [(String, (Project) -> JSON)] = [
            (PartPath.project, ProjectParts.projectPart), (PartPath.story, ProjectParts.storyPart),
            (PartPath.decisions, ProjectParts.decisionsPart),
        ]
        for (path, part) in others {
            let new = part(project)
            if part(last) != new { changed.updateValue(new, forKey: path) }
        }
        // The writing history goes along with a change to the project and is never the reason for a record.
        if changed.isEmpty { return }
        for year in Set(package.writing.years.keys).union(lastWriting.years.keys)
        where package.writing.years[year] != lastWriting.years[year] {
            changed.updateValue(package.writing.years[year]?.json, forKey: PartPath.history(year))
        }

        try writePictures(package)
        let record = Self.encode(Record(base: base, parts: changed))
        let whole = merged.merging(changed) { _, new in new }
        let isFull = length + record.count > foldingSize
        if isFull || !isIntact {
            // Also when something else removed or shortened the file: adding to it would leave a hole.
            try replaceAll(with: whole.filter { $0.value != nil }, base: base)
            // One long project must not be folded again on every keystroke.
            if isFull { foldingSize = max(foldingSize, length * 2) }
        } else {
            try append(record)
            merged = whole
        }
        self.last = project
        lastWriting = package.writing
    }

    private mutating func replaceAll(with parts: [String: JSON?], base: String?) throws {
        let record = Self.encode(Record(base: base, parts: parts))
        let new = folder.appending(path: "journal.new")
        try? FileManager.default.removeItem(at: new)
        try Disk.write(record, to: new)
        try Disk.move(new, to: file)
        try Disk.flush(folder)
        length = record.count
        merged = parts
        self.base = base
    }

    private func writePictures(_ package: ProjectPackage) throws {
        for (name, data) in package.unsavedPictures {
            let url = pictures.appending(path: name.description)
            if FileManager.default.fileExists(atPath: url.path) { continue }
            try FileManager.default.createDirectory(at: pictures, withIntermediateDirectories: true)
            let partial = pictures.appending(path: "\(name).new")
            try? FileManager.default.removeItem(at: partial)
            try Disk.write(data, to: partial)
            try Disk.move(partial, to: url)
        }
    }

    /// Whether everything recorded so far is still in the file.
    private var isIntact: Bool {
        let size = try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber
        return (size?.intValue ?? 0) >= length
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
        guard let journal = recoverWithoutFile(), journal.project != package.project else { return .nothing }
        if base == package.savedState || passedThrough(package.project), package.access == .editable {
            var recovered = package
            recovered.project = journal.project
            // A journal from before the writing history says nothing about it, so the file's own years stay.
            let unmentioned = package.writing.years.filter { merged[PartPath.history($0.key)] == nil }
            recovered.writing = journal.writing
            recovered.writing.years.merge(unmentioned) { known, _ in known }
            recovered.restoreUnsavedPictures(journal.unsavedPictures)
            return .unsavedChanges(recovered)
        }
        var copy = journal
        for name in copy.missingPictures() {
            if let data = try? package.picture(name) { copy.restoreUnsavedPictures([name: data]) }
        }
        return .separateCopy(copy)
    }

    /// Whether the project was once exactly as the file has it. Then the file is simply older: it was saved in
    /// the background while writing went on, and the app was gone before the journal heard of it.
    private func passedThrough(_ project: Project) -> Bool {
        let target = ProjectParts.encode(project)
        var parts: [String: JSON] = [:]
        var base: String??
        for record in found {
            if base != .some(record.base) { parts = [:] }
            base = .some(record.base)
            let changed = record.parts.filter { PartPath.historyYear(from: $0.key) == nil }
            for (path, part) in changed { parts[path] = part }
            // Comparing the few parts that just changed rules out nearly every record at once.
            if changed.allSatisfy({ target[$0.key] == $0.value }), parts == target { return true }
        }
        return false
    }

    /// What the journal holds, for a project that was never saved or whose file is gone.
    /// Pictures that were only in the file are then missing, and `missingPictures` names them.
    public func recoverWithoutFile() -> ProjectPackage? {
        guard let json = merged[PartPath.project], json != nil else { return nil }
        let parts = merged.compactMapValues { $0 }.mapValues { Result<JSON, any Error>.success($0) }
        let (project, notices) = ProjectParts.decode(parts, fallbackID: ProjectID(UUID()))
        guard !notices.contains(where: { $0.path == PartPath.project && $0.kind == .damaged }) else { return nil }
        var package = ProjectPackage(project: project)
        package.writing = ProjectParts.decodeWriting(parts).writing
        package.restoreUnsavedPictures(storedPictures())
        return package
    }

    private func storedPictures() -> [AssetName: Data] {
        var found: [AssetName: Data] = [:]
        for name in (try? FileManager.default.contentsOfDirectory(atPath: pictures.path)) ?? [] {
            guard let asset = AssetName(name), let data = try? Data(contentsOf: pictures.appending(path: name)),
                  sha256(data) == asset.fingerprint
            else { continue }
            found[asset] = data
        }
        return found
    }

    // MARK: Records

    /// A record is one line with its fingerprint and length, then its content.
    private static func encode(_ record: Record) -> Data {
        let content = record.json.data
        return Data("\(sha256(content)) \(content.count)\n".utf8) + content
    }

    private static func records(in data: Data) -> (records: [Record], length: Int) {
        var records: [Record] = []
        var position = data.startIndex
        while position < data.endIndex {
            guard let lineEnd = data[position...].firstIndex(of: 0x0A) else { break }
            let line = String(decoding: data[position..<lineEnd], as: UTF8.self).split(separator: " ")
            guard line.count == 2, let count = Int(line[1]), count >= 0, count <= data.endIndex - lineEnd - 1 else { break }
            let content = Data(data[(lineEnd + 1)..<(lineEnd + 1 + count)])
            guard sha256(content) == line[0], let json = try? JSON(data: content),
                  let record = try? Record(json: json)
            else { break }
            records.append(record)
            position = lineEnd + 1 + count
        }
        return (records, position - data.startIndex)
    }
}
