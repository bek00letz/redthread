import Darwin
import Foundation
import ProjectModel

/// Remembers, on this Mac only, what changed since the last save, so a crash costs seconds of writing.
///
/// The app gives each project its own folder outside the project. The first record holds the whole project,
/// so the journal can bring it back whatever happened to the file. Every later one holds the full text of
/// the parts that changed, is written to the end of one file, and carries its own fingerprint. A record
/// cut short by a crash is recognised and ignored; the others still count, those before it and those after it.
///
/// Two things are never guessed. A journal that cannot be read is not an empty one, so opening it fails. And the
/// journal knows which files of the project were read when it began, so a chapter it says nothing about is one that
/// had not arrived, not one that was deleted.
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
        /// The fingerprints of the project's files as they were read, in a record that begins a journal. Nil in the
        /// others, and in those from before this was written down.
        var read: [String: String]?
        /// The fingerprints of parts the author did not write in: each stands in for one that the file could not give.
        /// In the same records as `read`.
        var standIns: [String: String]?
        /// `ProjectPackage.removedElsewhere`. Without it a pasted place would look like a loss after a crash.
        var removed: Set<AssetName> = []
        /// A save that writes something else than the journal has. Nil in every other record.
        var planned: Planned?

        var json: JSON {
            var fields = FieldWriter()
            fields.set("base", text: base.map { ExactString($0) })
            fields.set("parts", .array(parts.keys.sorted().map { path in
                var part = FieldWriter()
                part.set("path", .string(ExactString(path)))
                part.set("content", parts[path] ?? nil)
                return part.finish(JSONObject())
            }))
            fields.set("read", read.map(Self.list))
            if let standIns, !standIns.isEmpty { fields.set("standIns", Self.list(standIns)) }
            if !removed.isEmpty { fields.set("removedPictures", .array(removed.map(\.description).sorted().map { .string(ExactString($0)) })) }
            if let planned {
                fields.set("planned", Self.list(planned.files))
                fields.set("leaving", .array(planned.pictures.map(\.description).sorted().map { .string(ExactString($0)) }))
            }
            return fields.finish(JSONObject())
        }

        private static func list(_ files: [String: String]) -> JSON {
            .array(files.keys.sorted().map { path in
                var file = FieldWriter()
                file.set("path", .string(ExactString(path)))
                file.set("sha256", files[path].map { .string(ExactString($0)) })
                return file.finish(JSONObject())
            })
        }

        private static func files(_ list: JSON?, _ place: String) throws -> [String: String]? {
            guard let list else { return nil }
            guard case .array(let list) = list else { throw FormatError(place: place, reason: "expected a list") }
            var files: [String: String] = [:]
            for value in list {
                var file = try FieldReader(value, place: place)
                files[try file.requiredText("path").string] = try file.requiredText("sha256").string
            }
            return files
        }

        init(
            base: String?, parts: [String: JSON?], read: [String: String]? = nil, standIns: [String: String]? = nil, removed: Set<AssetName>
        ) {
            self.base = base
            self.parts = parts
            self.read = read
            self.standIns = standIns
            self.removed = removed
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
            read = try Self.files(fields.value("read"), "journal.read")
            standIns = try Self.files(fields.value("standIns"), "journal.standIns")
            for case .string(let name) in try fields.values("removedPictures") { if let name = AssetName(name.string) { removed.insert(name) } }
            if let files = try Self.files(fields.value("planned"), "journal.planned") {
                var pictures: Set<AssetName> = []
                for case .string(let name) in try fields.values("leaving") { if let name = AssetName(name.string) { pictures.insert(name) } }
                planned = Planned(files: files, pictures: pictures)
            }
        }
    }

    /// Pictures are about to leave the file, and their places the book. The file comes first, so until the open book follows,
    /// the journal has the text as it was before.
    private struct Planned {
        /// The fingerprints of the parts that will be other ones.
        var files: [String: String]
        var pictures: Set<AssetName>
    }

    public enum JournalError: Error, Hashable, Sendable {
        /// The journal holds writing from before a crash. Recover it, then `reset`.
        case holdsEarlierWork
        /// There is a journal, and the Mac could not read it. It may hold writing that is nowhere else.
        case unreadable
    }

    public let folder: URL
    /// Where a damaged journal is kept before its place is used again.
    private let asideFolder: URL
    /// Some of what was in the journal cannot be read. The rest counts, and the whole of it is set aside before
    /// anything is written over it.
    public private(set) var isDamaged = false
    /// The folder the damaged journal was put in, with its pictures.
    public private(set) var setAside: URL?
    /// Above this many bytes the records are folded into one.
    package var foldingSize = 4 << 20
    private var last: Project?
    private var lastWriting = WritingHistory()
    private var base: String?
    /// It holds writing from before a crash that is not in the project yet.
    public private(set) var holdsEarlierWork = false
    /// The files of the project as they were read when this journal began. Nil if it doesn't say.
    private var read: [String: String]?
    /// The parts in it that stood in for one of the file when it began, as they were then.
    private var standIns: [String: String] = [:]
    private var removed: Set<AssetName> = []
    /// Every part of the project as last recorded. Nil means it was deleted.
    private var merged: [String: JSON?] = [:]
    /// Length of the file up to its last complete record.
    private var length = 0
    /// The records found when the journal was opened, for telling whether a file is one of its earlier states.
    private var found: [Record] = []

    private var file: URL { folder.appending(path: "journal") }
    private var pictures: URL { folder.appending(path: "pictures", directoryHint: .isDirectory) }

    /// Opens the journal in a folder, creating it if needed. Existing records are read, not erased.
    /// - Parameter setAside: the folder for journals that are damaged.
    public init(folder: URL, setAside: URL? = nil) throws {
        self.folder = folder
        asideFolder = setAside ?? folder.appending(path: "damaged", directoryHint: .isDirectory)
        try load()
    }

    private mutating func load() throws {
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch {
            // Only what is certainly not there is empty.
            var info = stat()
            if lstat(file.path, &info) != 0, errno == ENOENT { return }
            throw JournalError.unreadable
        }
        let found = Self.records(in: data)
        length = found.length
        isDamaged = found.isDamaged
        self.found = found.records
        replay()
        holdsEarlierWork = !merged.isEmpty
    }

    /// Puts together what the records say, one after the other.
    private mutating func replay() {
        (merged, base, read, standIns, removed) = ([:], nil, nil, [:], [])
        for record in found {
            if record.base != base {
                merged = [:]
                read = nil
                standIns = [:]
                removed = []
            }
            base = record.base
            removed.formUnion(record.removed)
            merged.merge(record.parts) { _, new in new }
            read = record.read ?? read
            standIns = record.standIns ?? standIns
        }
    }

    /// Writes down that a save is about to take pictures out of the file, and what it will make of the text. If the app is
    /// gone right after it, the file is known as one that was saved from here.
    /// - Parameters:
    ///   - package: the open book as it is. It is recorded first, so that whatever is typed from here on follows the plan.
    ///   - before: the text the save began with.
    ///   - after: the same without the pictures.
    public mutating func plan(
        removing pictures: Set<AssetName>, in package: ProjectPackage, from before: Project, to after: Project
    ) throws {
        try record(package)
        let old = ProjectParts.encode(before), new = ProjectParts.encode(after), now = ProjectParts.encode(package.project)
        let changed = new.filter { old[$0.key] != $0.value }
        // Something typed in one of them since then isn't in that save, so the file could not speak for it.
        if changed.isEmpty || changed.keys.contains(where: { now[$0] != old[$0] }) { return }
        let files = changed.mapValues { sha256($0.data) }
        var record = Record(base: base, parts: [:], removed: [])
        record.planned = Planned(files: files, pictures: pictures)
        try append(Self.encode(record))
    }

    /// This journal, if such a save was done, with the file's own parts where that save stands.
    /// - Returns: the pictures that left with it as well.
    private func following(_ package: ProjectPackage) -> (journal: RecoveryJournal, gone: Set<AssetName>) {
        let there = package.readState
        var journal = self, gone: Set<AssetName> = []
        for (index, record) in found.enumerated() {
            guard let planned = record.planned, planned.files.allSatisfy({ there[$0.key] == $0.value }) else { continue }
            let parts = ProjectParts.encode(package.project)
            for path in planned.files.keys { journal.found[index].parts.updateValue(parts[path], forKey: path) }
            gone.formUnion(planned.pictures)
        }
        if !gone.isEmpty { journal.replay() }
        return (journal, gone)
    }

    /// Starts afresh with a package that was just opened, recovered or saved. What the journal held before
    /// is replaced in one step, so a crash here leaves either the old record or the new one.
    public mutating func reset(to package: ProjectPackage) throws {
        try makeFolder()
        try keepDamaged()
        try writePictures(package)
        let read = package.readState
        removed = package.removedElsewhere
        var parts = package.parts.mapValues { Optional($0) }
        // Silence means that a file was never read, so what the author deleted is said.
        for path in read.keys where parts[path] == nil && PartPath.historyYear(from: path) == nil {
            parts.updateValue(nil, forKey: path)
        }
        try replaceAll(with: parts, base: package.savedState, read: read, standIns: package.standInState)
        last = package.project
        lastWriting = package.writing
        holdsEarlierWork = false
        found = []
        let needed = Set(package.unsavedPictures.keys.map(\.description))
        for name in (try? FileManager.default.contentsOfDirectory(atPath: pictures.path)) ?? [] where !needed.contains(name) {
            try? FileManager.default.removeItem(at: pictures.appending(path: name))
        }
    }

    /// Says that what the journal held is in the project now, without writing anything. The next `record` replaces it
    /// in one step. For when the disk is full: the project can be opened, and the old journal stays until there is room.
    public mutating func takeUp() {
        holdsEarlierWork = false
        last = nil
    }

    /// Ends the journal, when everything in it is safe elsewhere or the author chose not to keep it. What could not be
    /// read is set aside first, because nobody has seen it.
    public mutating func remove() throws {
        try keepDamaged()
        if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
    }

    /// A folder comes with the first record, so opening a project needs no room on the disk.
    private func makeFolder() throws {
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
    }

    /// Copies a damaged journal to where it stays, before its place is used again. Its pictures go along, because they
    /// may be nowhere else, and a damaged record can't say which it needs.
    private mutating func keepDamaged() throws {
        guard isDamaged else { return }
        let files = FileManager.default
        try files.createDirectory(at: asideFolder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let name = "\(folder.lastPathComponent)-\(sha256(try Data(contentsOf: file)).prefix(12))"
        let copy = asideFolder.appending(path: name)
        if !files.fileExists(atPath: copy.path) {
            let partial = asideFolder.appending(path: "\(name).new")
            try? files.removeItem(at: partial)
            try files.createDirectory(at: partial, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try files.copyItem(at: file, to: partial.appending(path: file.lastPathComponent))
            if files.fileExists(atPath: pictures.path) {
                try files.copyItem(at: pictures, to: partial.appending(path: pictures.lastPathComponent))
            }
            try Disk.move(partial, to: copy)
        }
        setAside = copy
        isDamaged = false
    }

    /// Records what changed since the last record. Cheap when little did.
    public mutating func record(_ package: ProjectPackage) throws {
        // Writing on would push out what the author has not been offered yet.
        if holdsEarlierWork { throw JournalError.holdsEarlierWork }
        // Another chapter can have arrived without any change to the manifest.
        guard let last, base == package.savedState, read == package.readState, standIns == package.standInState else {
            return try reset(to: package)
        }
        let project = package.project
        var changed: [String: JSON?] = [:]
        for (id, section) in project.sections where last.sections[id] != section {
            changed.updateValue(section.json, forKey: PartPath.section(id))
        }
        for id in last.sections.keys where project.sections[id] == nil {
            changed.updateValue(nil, forKey: PartPath.section(id))
        }
        if last.board != project.board { changed.updateValue(project.board?.json, forKey: PartPath.board) }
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
        removed = package.removedElsewhere
        let record = Self.encode(Record(base: base, parts: changed, removed: removed))
        let whole = merged.merging(changed) { _, new in new }
        let isFull = length + record.count > foldingSize
        if isFull || !isIntact {
            // Also when something else removed or shortened the file: adding to it would leave a hole.
            let known = read
            try replaceAll(with: whole.filter { $0.value != nil || known?[$0.key] != nil }, base: base, read: known, standIns: standIns)
            // One long project must not be folded again on every keystroke.
            if isFull { foldingSize = max(foldingSize, length * 2) }
        } else {
            try append(record)
            merged = whole
        }
        self.last = project
        lastWriting = package.writing
    }

    private mutating func replaceAll(
        with parts: [String: JSON?], base: String?, read: [String: String]?, standIns: [String: String]
    ) throws {
        try makeFolder()
        let record = Self.encode(Record(base: base, parts: parts, read: read, standIns: standIns, removed: removed))
        let new = folder.appending(path: "journal.new")
        try? FileManager.default.removeItem(at: new)
        try Disk.write(record, to: new)
        try Disk.move(new, to: file)
        try Disk.flush(folder)
        length = record.count
        merged = parts
        self.base = base
        self.read = read
        self.standIns = standIns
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

    /// Gives a project back what stood in for the parts its file still can't give. That is not unsaved writing, only what
    /// this Mac last had of them. The journal also knows which parts this Mac had read (`ProjectPackage.settle`). It comes
    /// before `recover`.
    public func fillGaps(in package: inout ProjectPackage) {
        guard holdsEarlierWork else { return }
        package.fillGaps { path in
            guard let mark = standIns[path] ?? read?[path] else { return nil }
            // As it was at the beginning. What the author wrote in it since is for `recover`.
            for record in found { if let part = record.parts[path] ?? nil, sha256(part.data) == mark { return part } }
            return nil
        }
        package.settle(knowing: read ?? [:])
    }

    /// Whether a part of the journal is as it was when it began to stand in for one of the file.
    private func isStandIn(_ path: String, _ part: JSON?) -> Bool {
        guard let mark = standIns[path], let part else { return false }
        return sha256(part.data) == mark
    }

    /// What to do with the journal now that a file was opened. Changes nothing on disk.
    ///
    /// The two are only put together if every file the journal knows is as it was in one of the journal's own states:
    /// as it was read, or as it was saved later while writing went on. Files that are missing or damaged come from
    /// the journal, and files the journal never read come from the project.
    public func recover(for package: ProjectPackage) -> Recovery {
        guard holdsEarlierWork else { return .nothing }
        let (journal, gone) = following(package)
        if !gone.isEmpty { return journal.recover(for: package, without: gone) }
        return recover(for: package, without: [])
    }

    private func recover(for package: ProjectPackage, without gone: Set<AssetName>) -> Recovery {
        if package.access == .editable, var recovered = putTogether(with: package) {
            // What the author wrote on in has them again, as it was before the save.
            var ids = IdentityMaker()
            for name in gone where recovered.isRemoved(name) { try? recovered.project.removePicture(name, ids: &ids) }
            return recovered.project == package.project ? .nothing : .unsavedChanges(recovered)
        }
        // Of a damaged file the journal may hold a whole one, also without anything new in it.
        let isRescue = package.access != .editable && package.access.canBeCopied
        guard hasNews(besides: package.openGaps) && !isAsSaved(package) || isRescue, var copy = recoverWithoutFile(fallbackID: package.project.id) else { return .nothing }
        if copy.project == package.project { return .nothing }
        for id in copy.project.outline.all where copy.project.sections[id] == nil && merged[PartPath.section(id)] == nil {
            guard let section = package.project.sections[id] else { continue }
            copy.project.takeIn(section)
            copy.notices.removeAll { $0.path == PartPath.section(id) }
        }
        copy.takeRemovals(from: package)
        for name in copy.missingPictures() {
            if let data = try? package.picture(name) { copy.restoreUnsavedPictures([name: data]) }
        }
        return .separateCopy(copy)
    }

    /// Whether a project's file has everything that is in the journal, so the journal can be used for something else.
    public func isContained(in package: ProjectPackage) -> Bool {
        !holdsEarlierWork || following(package).journal.putTogether(with: package)?.project == package.project && standIns.keys.allSatisfy { path in
            merged[path].flatMap { $0 } == ProjectPackage.part(path, of: package.project, package.writing)
        }
    }

    /// The project with everything from the journal. Nil if the file was changed since by something else.
    private func putTogether(with package: ProjectPackage) -> ProjectPackage? {
        let disk = DiskState(package)
        guard isLater(than: disk) else { return nil }
        var parts = ProjectParts.encode(package.project)
        for (path, part) in merged where PartPath.historyYear(from: path) == nil {
            // The file says better what this part is, if it can.
            if isOnlyAGap(path, part, in: disk) || isStandIn(path, part) { continue }
            // It came after the author wrote in what was here. There are two of it now.
            if let there = disk.fingerprints[path], there != read?[path], read != nil, !hasSaved(path, disk) { return nil }
            parts[path] = part
        }
        let (project, notices) = ProjectParts.decode(parts.mapValues { .success($0) }, fallbackID: package.project.id)
        var recovered = package
        recovered.project = project
        recovered.notices = package.notices.filter { notice in
            // What the journal gave back is no longer missing.
            !((notice.kind == .missing || notice.kind == .damaged) && merged[notice.path].flatMap { $0 } != nil)
        } + notices.filter { !package.notices.contains($0) && $0.kind != .missing }
        recovered.writing = writing(besides: package.writing)
        recovered.restoreUnsavedPictures(storedPictures())
        recovered.removedElsewhere = removed
        let known = (read ?? [:]).merging(standIns) { read, _ in read }
        recovered.settle(knowing: known)
        recovered.standInAsWritten(known)
        return recovered
    }

    /// Whether a file is one that was saved from this journal.
    private func hasSaved(_ path: String, _ disk: DiskState) -> Bool {
        found.contains { record in record.parts[path].map { disk.agrees(path, with: $0) } ?? false }
    }

    /// The files of a project as they were found.
    private struct DiskState {
        let parts: [String: JSON]
        let fingerprints: [String: String]
        let listed: [String: String]
        /// Files that belong to the project and are not there, or cannot be read.
        let waiting: Set<String>
        let savedState: String?

        init(_ package: ProjectPackage) {
            parts = ProjectParts.encode(package.project)
            fingerprints = package.readState
            listed = package.filesListed
            waiting = Set(package.notices.filter { [.missing, .damaged, .stillOnItsWay].contains($0.kind) }.map(\.path))
                .union(package.unreadableFiles)
            savedState = package.savedState
        }

        /// Whether a file is as the journal has it at some moment. A deleted one has to be gone.
        func agrees(_ path: String, with part: JSON?) -> Bool {
            guard let part else { return fingerprints[path] == nil }
            if waiting.contains(path) { return true }
            guard let fingerprint = fingerprints[path] else { return false }
            return parts[path] == part || sha256(part.data) == fingerprint
        }

        func agrees(_ path: String, withFingerprint fingerprint: String) -> Bool {
            waiting.contains(path) || fingerprints[path] == fingerprint
        }
    }

    /// Whether the journal goes on from the project as its file has it. The file may be an earlier state of the
    /// journal: it was saved in the background while writing went on, and the app was gone before the journal
    /// heard of it.
    private func isLater(than disk: DiskState) -> Bool {
        func isText(_ path: String) -> Bool { PartPath.historyYear(from: path) == nil }
        var known = read
        if known == nil, base == disk.savedState {
            // From before the journal wrote down what was read. The manifest is the same, and it says it too.
            known = disk.listed.filter { found.first?.parts[$0.key] != nil }
        }
        if let known, known.allSatisfy({ !isText($0.key) || disk.agrees($0.key, withFingerprint: $0.value) }) {
            return true
        }
        // Following only the parts that changed keeps this quick, however long the journal is.
        var wrong = Set((known ?? [:]).filter { isText($0.key) && !disk.agrees($0.key, withFingerprint: $0.value) }.keys)
        for record in found {
            for (path, part) in record.parts where isText(path) {
                if isOnlyAGap(path, part, in: disk) || isStandIn(path, part) || disk.agrees(path, with: part) {
                    wrong.remove(path)
                } else {
                    wrong.insert(path)
                }
            }
            if wrong.isEmpty { return true }
        }
        return false
    }

    /// Journals used to hold an empty story in place of one that could not be read. It says nothing about the real one.
    private func isOnlyAGap(_ path: String, _ part: JSON?, in disk: DiskState) -> Bool {
        guard read == nil, path == PartPath.story || path == PartPath.decisions, disk.fingerprints[path] != nil else {
            return false
        }
        return part == ProjectParts.encode(Project(id: ProjectID(UUID())))[path]
    }

    /// Whether the journal holds anything that was not in the file when it began.
    public var hasNews: Bool { hasNews(besides: Set(standIns.keys)) }

    /// - Parameter gaps: the parts that only the journal has. The author didn't write in what stands in for the others,
    ///   and by now they arrived, or were deleted elsewhere.
    private func hasNews(besides gaps: Set<String>) -> Bool {
        guard let read else { return true }
        return merged.contains { path, part in
            if PartPath.historyYear(from: path) != nil || part.map({ sha256($0.data) }) == read[path] { return false }
            return !isStandIn(path, part) || gaps.contains(path)
        }
    }

    /// Whether a journal from before it was written down what was read is exactly what its file was then. That file was
    /// replaced since. But the journal knows the fingerprint of its list of files, and a list made of the journal's own
    /// parts, and otherwise of what this file lists, has that fingerprint only if nothing else was in it.
    private func isAsSaved(_ package: ProjectPackage) -> Bool {
        guard read == nil, let base else { return false }
        return package.savedState(with: merged.compactMapValues { $0 }) == base
    }

    /// The writing history of the journal, with what only the file knows.
    private func writing(besides file: WritingHistory) -> WritingHistory {
        var writing = ProjectParts.decodeWriting(contents).writing
        for (year, words) in file.years {
            let path = PartPath.history(year)
            // A journal from before the writing history says nothing about it, so the file's own years stay.
            guard merged[path] != nil else {
                writing.years[year] = words
                continue
            }
            let isEarlier = read?[path] == sha256(words.json.data) || found.contains { $0.parts[path] == words.json }
            if !isEarlier { writing.takeIn(words, of: year) }
        }
        return writing
    }

    private var contents: [String: Result<JSON, any Error>] { merged.compactMapValues { $0 }.mapValues { .success($0) } }

    /// What the journal holds, for a project that was never saved or whose file is gone. Nil if it holds nothing.
    /// Pictures that were only in the file are then missing, and `missingPictures` names them. If the order of the
    /// project was in a damaged record, its sections are all under Not placed.
    public func recoverWithoutFile(fallbackID: ProjectID = ProjectID(UUID())) -> ProjectPackage? {
        let parts = contents
        guard parts[PartPath.project] != nil || parts.keys.contains(where: { PartPath.section(from: $0) != nil }) else { return nil }
        let (project, notices) = ProjectParts.decode(parts, fallbackID: fallbackID)
        var package = ProjectPackage(project: project, notices: notices)
        package.writing = ProjectParts.decodeWriting(parts).writing
        package.restoreUnsavedPictures(storedPictures())
        package.removedElsewhere = removed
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

    /// Whether every byte of a journal can be read, so that nothing it says is unknown. Changes nothing.
    public static func isWhole(in folder: URL) -> Bool {
        guard let data = try? Data(contentsOf: folder.appending(path: "journal")) else { return false }
        let found = records(in: data)
        return !data.isEmpty && !found.isDamaged && found.length == data.count
    }

    /// Reads every record that is whole. A crash while writing can cut the last one short, which is nothing unusual.
    /// Anything else that cannot be read is damage, and what comes after it is still found.
    private static func records(in data: Data) -> (records: [Record], length: Int, isDamaged: Bool) {
        var records: [Record] = []
        var position = data.startIndex, length = 0, isDamaged = false
        while position < data.endIndex {
            if let (record, end) = record(in: data, at: position) {
                records.append(record)
                position = end
                length = end - data.startIndex
            } else if let next = nextRecord(in: data, after: position) {
                isDamaged = true
                position = next
            } else {
                isDamaged = isDamaged || !isCutShort(data[position...])
                break
            }
        }
        return (records, length, isDamaged)
    }

    private static func record(in data: Data, at position: Int) -> (Record, end: Int)? {
        guard let lineEnd = data[position...].prefix(headerLimit).firstIndex(of: 0x0A) else { return nil }
        let line = String(decoding: data[position..<lineEnd], as: UTF8.self).split(separator: " ")
        guard line.count == 2, let count = Int(line[1]), count >= 0, count <= data.endIndex - lineEnd - 1 else { return nil }
        let content = Data(data[(lineEnd + 1)..<(lineEnd + 1 + count)])
        guard sha256(content) == line[0], let json = try? JSON(data: content), let record = try? Record(json: json) else {
            return nil
        }
        return (record, lineEnd + 1 + count)
    }

    /// A fingerprint, a space, a length and the end of the line.
    private static let headerLimit = 64 + 1 + 20 + 1

    private static func nextRecord(in data: Data, after position: Int) -> Int? {
        var search = position
        while let lineEnd = data[search...].firstIndex(of: 0x0A) {
            var start = lineEnd
            while start > position, (0x30...0x39).contains(data[start - 1]) { start -= 1 }
            start -= 65
            if start > position, record(in: data, at: start) != nil { return start }
            search = lineEnd + 1
        }
        return nil
    }

    /// Whether this is the beginning of a record and nothing else.
    private static func isCutShort(_ rest: Data) -> Bool {
        func isHex(_ byte: UInt8) -> Bool { (0x30...0x39).contains(byte) || (0x61...0x66).contains(byte) }
        guard let lineEnd = rest.prefix(headerLimit).firstIndex(of: 0x0A) else {
            return rest.count < headerLimit && rest.prefix(64).allSatisfy(isHex)
        }
        let line = String(decoding: rest[..<lineEnd], as: UTF8.self).split(separator: " ")
        guard line.count == 2, line[0].utf8.count == 64, line[0].utf8.allSatisfy(isHex), let count = Int(line[1]) else { return false }
        return count > rest.endIndex - lineEnd - 1
    }
}
