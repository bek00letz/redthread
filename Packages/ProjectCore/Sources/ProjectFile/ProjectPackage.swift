import Foundation
import ProjectModel

public enum PackageError: Error, Hashable, Sendable {
    /// There is no project at this address.
    case notAProject
    /// Opened for reading only, for the reason in `access`.
    case readOnly
    /// The file changed since it was opened, here or on another Mac. Nothing was written.
    case changedOnDisk
    /// The file was moved or deleted while open. Nothing was written.
    case fileIsGone
    /// Something else is already at this address.
    case somethingElseIsThere
    /// The new copy did not read back the same. The old file was not touched.
    case didNotReadBack([String])
    /// The project has no file yet.
    case neverSaved
    case noSuchVersion
    case noSuchPicture
}

/// A project as a file: a folder the Finder shows as one document.
///
/// The project itself is a plain value. This adds what only matters on disk: pictures, versions,
/// files this version does not know, parts that could not be read, and the state the file was in.
public struct ProjectPackage: Sendable {
    public enum Access: Hashable, Sendable {
        case editable
        case readOnly(Reason)

        public enum Reason: Hashable, Sendable {
            case newerFormat(FormatVersion)
            /// Without the manifest there is no telling which version wrote the file.
            case unreadableManifest
            /// The order of the project is lost. Its sections are all under Not placed.
            case unreadableProject
        }
    }

    public var project: Project
    /// How much was written when. Beside the project, not in it: no undo or version takes it back, and a change
    /// to it alone is no reason to save. It goes along whenever the project is saved.
    public var writing = WritingHistory()
    public private(set) var access: Access
    /// What the author should know about how the file was found.
    public private(set) var notices: [Notice]
    public private(set) var format: FormatVersion
    public private(set) var location: URL?

    private var newAssets: [AssetName: Data] = [:]
    private var newVersionFiles: [String: Data] = [:]
    /// Files that were read into the project. Once read, the project decides whether they stay.
    private var owned: Set<String> = []
    private var damaged: Set<String> = []
    /// How every file on disk was when it was read or written.
    private var entries: [String: Manifest.Entry] = [:]
    private var manifestExtras = JSONObject()
    /// Tells one saved state from another. Nil until the project is first saved.
    public private(set) var savedState: String?

    public init(project: Project) {
        self.project = project
        access = .editable
        notices = []
        format = .current
    }

    /// Everything saving and the journal write for the author, as files.
    package var parts: [String: JSON] {
        ProjectParts.encode(project).merging(ProjectParts.encode(writing)) { part, _ in part }
    }
}

// MARK: - Opening

extension ProjectPackage {
    public static func open(_ url: URL) throws -> ProjectPackage {
        try finishInterruptedMove(to: url)
        return try read(url)
    }

    private static func read(_ url: URL) throws -> ProjectPackage {
        let listing = try Listing(url)
        guard listing.files.contains(PartPath.manifest) || listing.files.contains(PartPath.project)
                || listing.files.contains(where: { PartPath.section(from: $0) != nil })
        else { throw PackageError.notAProject }

        var notices: [Notice] = []
        var access = Access.editable
        var manifest: Manifest?
        var savedState: String?
        do {
            let data = try listing.data(PartPath.manifest)
            savedState = sha256(data)
            manifest = try Manifest(json: JSON(data: data))
        } catch {
            access = .readOnly(.unreadableManifest)
            notices.append(Notice(
                listing.files.contains(PartPath.manifest) ? .damaged : .missing, PartPath.manifest,
                detail: String(describing: error)
            ))
        }
        if let format = manifest?.format, format.major > FormatVersion.current.major {
            access = .readOnly(.newerFormat(format))
        }

        var parts: [String: Result<JSON, any Error>] = [:]
        var entries: [String: Manifest.Entry] = [:]
        var damagedPictures: Set<String> = []
        for path in listing.files where path != PartPath.manifest {
            let known = manifest?.files[path]
            // Pictures can be large, and their names already are their fingerprints. Only their size is
            // checked here, their bytes by `checkPictures`.
            let picture = PartPath.assetName(from: path)
            if let picture, let known, known.fingerprint == picture.fingerprint, listing.size(path) == known.bytes {
                entries[path] = known
                continue
            }
            let isPart = path == PartPath.project || path == PartPath.story || path == PartPath.decisions
                || PartPath.section(from: path) != nil || PartPath.historyYear(from: path) != nil
            let result = Result { try listing.data(path) }
            if case .success(let data) = result {
                let entry = Manifest.Entry(bytes: data.count, fingerprint: sha256(data))
                entries[path] = entry
                if let picture, picture.fingerprint != entry.fingerprint {
                    damagedPictures.insert(path)
                    notices.append(Notice(.damaged, path))
                } else if let known, known != entry {
                    notices.append(Notice(.changedOutside, path))
                }
            }
            if isPart { parts[path] = result.flatMap { data in Result { try JSON(data: data) } } }
        }

        let decoded = ProjectParts.decode(
            parts, fallbackID: manifest?.project ?? ProjectID(UUID())
        )
        let history = ProjectParts.decodeWriting(parts)
        let found = decoded.notices + history.notices
        let damaged = Set(found.filter { $0.kind == .damaged }.map(\.path))
        notices += found
        if decoded.notices.contains(where: {
            $0.path == PartPath.project && ($0.kind == .damaged || $0.kind == .missing)
        }), access == .editable {
            access = .readOnly(.unreadableProject)
        }

        let reported = Set(notices.map(\.path))
        let onDisk = Set(listing.files)
        for path in (manifest?.files.keys.sorted() ?? []) where !onDisk.contains(path) && !reported.contains(path) {
            notices.append(Notice(.missing, path))
        }
        for path in listing.files where path.hasPrefix(PartPath.setAside) {
            notices.append(Notice(.setAside, path))
        }

        var package = ProjectPackage(project: decoded.project)
        package.writing = history.writing
        package.access = access
        package.notices = notices
        package.format = manifest?.format ?? .current
        package.location = url
        package.owned = Set(parts.keys).subtracting(damaged)
        package.damaged = damaged.union(damagedPictures)
        package.entries = entries
        package.manifestExtras = manifest?.extras ?? JSONObject()
        package.savedState = savedState
        for name in package.missingPictures().sorted(by: { $0.description < $1.description })
        where !package.notices.contains(where: { $0.path == PartPath.asset(name) }) {
            package.notices.append(Notice(.missing, PartPath.asset(name)))
        }
        return package
    }

    /// Lets go of the file, for example because it was deleted. The next save writes a new one.
    /// Only what is in memory comes along.
    public mutating func detach() {
        location = nil
        savedState = nil
        entries = [:]
        owned = []
        damaged = []
    }

    /// Takes over the file of a copy of this package that was saved in the background, while writing went on
    /// here. The project stays as it is now; pictures and versions added since are still waiting to be saved.
    public mutating func adoptFile(of saved: ProjectPackage) {
        location = saved.location
        savedState = saved.savedState
        format = saved.format
        owned = saved.owned
        damaged = saved.damaged
        entries = saved.entries
        manifestExtras = saved.manifestExtras
        newAssets = newAssets.filter { saved.entries[PartPath.asset($0.key)]?.fingerprint != $0.key.fingerprint }
        newVersionFiles = newVersionFiles.filter { saved.entries[$0.key] == nil }
    }

    /// Tells the package its file was moved or renamed while open.
    public mutating func moved(to url: URL) {
        if location != nil { location = url }
    }
}

/// Everything inside a package folder, by path. Links are listed but never followed.
struct Listing {
    let root: URL
    private(set) var files: [String] = []
    private(set) var folders: [String] = []
    private(set) var links: [String] = []
    private var sizes: [String: Int] = [:]

    init(_ root: URL) throws {
        self.root = root
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isFolder), isFolder.boolValue else {
            throw PackageError.notAProject
        }
        for path in try FileManager.default.subpathsOfDirectory(atPath: root.path).sorted() {
            // The Finder leaves these behind. They hold window positions, nothing of the author's.
            if path == ".DS_Store" || path.hasSuffix("/.DS_Store") { continue }
            let attributes = try FileManager.default.attributesOfItem(atPath: root.appending(path: path).path)
            switch attributes[.type] as? FileAttributeType {
            case .typeRegular?:
                files.append(path)
                sizes[path] = (attributes[.size] as? NSNumber)?.intValue ?? 0
            case .typeDirectory?: folders.append(path)
            case .typeSymbolicLink?: links.append(path)
            default: break
            }
        }
    }

    func size(_ path: String) -> Int { sizes[path] ?? 0 }

    func data(_ path: String) throws -> Data {
        guard sizes[path] != nil else { throw CocoaError(.fileReadNoSuchFile) }
        return try Data(contentsOf: root.appending(path: path))
    }
}

// MARK: - Saving

/// The points a save passes, in order. Tests stop it at every one of them.
public enum SaveStep: Hashable, Sendable {
    case checked
    case staged
    case partlyWritten(String)
    case wrote(String)
    case sealed
    case validated
    case movedAside
    case replaced
}

public struct SaveOptions: Sendable {
    /// The author agreed to replace whatever is at the new address.
    public var replacesSomethingElse: Bool
    /// A folder of the app's own. On a drive that cannot exchange two folders in one step, a sandboxed app
    /// may not leave the old file waiting beside the new one. The finished new file then waits here until it
    /// has arrived, and `interruptedSave` finds it if the app is stopped in between.
    public var safeFolder: URL?
    /// Off only in tests, to act like a volume that cannot exchange two folders in one step.
    package var usesSwap = true
    /// Used only in tests, to damage the new copy before it is read back.
    package var inspectCopy: (@Sendable (URL) throws -> Void)?

    public init(replacesSomethingElse: Bool = false, safeFolder: URL? = nil) {
        self.replacesSomethingElse = replacesSomethingElse
        self.safeFolder = safeFolder
    }
}

extension ProjectPackage {
    /// Saves where the project was opened from.
    public mutating func save(options: SaveOptions = SaveOptions(), step: (SaveStep) throws -> Void = { _ in }) throws {
        guard let location else { throw PackageError.neverSaved }
        try save(to: location, options: options, step: step)
    }

    /// Writes a complete new package beside the old one, reads it back, compares, and only then
    /// exchanges the two. If anything fails before that, the old file has not been touched.
    public mutating func save(
        to target: URL, options: SaveOptions = SaveOptions(), step: (SaveStep) throws -> Void = { _ in }
    ) throws {
        guard access == .editable else { throw PackageError.readOnly }
        let files = FileManager.default
        try Self.finishInterruptedMove(to: target)
        let targetExists = files.fileExists(atPath: target.path)
        let isSamePlace = location.map { $0.standardizedFileURL.path == target.standardizedFileURL.path } ?? false
        if targetExists, !isSamePlace, !options.replacesSomethingElse { throw PackageError.somethingElseIsThere }
        let source = try location.map(checkUnchanged)
        try step(.checked)

        // 1. Decide what the new package holds.
        let parts = self.parts.mapValues(\.data)
        var contents = parts
        contents.merge(newVersionFiles) { part, _ in part }
        for (name, data) in newAssets { contents[PartPath.asset(name)] = data }
        var carried: [(from: String, to: String)] = []
        var stillDamaged: Set<String> = []
        for path in (source?.files ?? []) + (source?.links ?? []) where path != PartPath.manifest {
            if damaged.contains(path) {
                if contents[path] == nil {
                    stillDamaged.insert(path)
                    carried.append((path, path))
                } else {
                    // The project has a new part of the same name. The unreadable one is set aside, not replaced.
                    let mark = entries[path]?.fingerprint.prefix(12) ?? "unread"
                    let name = path.replacingOccurrences(of: "/", with: "-")
                    carried.append((path, "\(PartPath.setAside)\(mark)-\(name)"))
                }
            } else if contents[path] == nil, !owned.contains(path) {
                carried.append((path, path))
            }
        }

        // 2. Write it aside, on the same volume.
        let workspace = try files.url(
            for: .itemReplacementDirectory, in: .userDomainMask,
            appropriateFor: target.deletingLastPathComponent(), create: true
        )
        defer { try? files.removeItem(at: workspace) }
        let staging = workspace.appending(path: target.lastPathComponent, directoryHint: .isDirectory)
        try files.createDirectory(at: staging, withIntermediateDirectories: false)
        try step(.staged)

        var folders: Set<String> = Set(source?.folders ?? [])
        for path in contents.keys + carried.map(\.to) {
            var folder = (path as NSString).deletingLastPathComponent
            while !folder.isEmpty {
                folders.insert(folder)
                folder = (folder as NSString).deletingLastPathComponent
            }
        }
        for folder in folders.sorted() {
            try files.createDirectory(at: staging.appending(path: folder), withIntermediateDirectories: true)
        }
        var written: [String: Manifest.Entry] = [:]
        if let source {
            for (from, to) in carried {
                try files.copyItem(at: source.root.appending(path: from), to: staging.appending(path: to))
                if source.links.contains(from) { continue }
                if PartPath.assetName(from: from) != nil, let known = entries[from] {
                    written[to] = known
                } else {
                    // Something else may have changed this file since it was opened. It is not ours to judge,
                    // so it is carried forward as it is now.
                    let data = try source.data(from)
                    written[to] = Manifest.Entry(bytes: data.count, fingerprint: sha256(data))
                }
                try step(.wrote(to))
            }
        }
        for path in contents.keys.sorted() {
            guard let data = contents[path] else { continue }
            try Disk.write(data, to: staging.appending(path: path)) { try step(.partlyWritten(path)) }
            written[path] = Manifest.Entry(bytes: data.count, fingerprint: sha256(data))
            try step(.wrote(path))
        }
        let newFormat = max(format, .current)
        let manifest = Manifest(format: newFormat, project: project.id, files: written, extras: manifestExtras)
        let manifestData = manifest.json.data
        for folder in folders { try Disk.flush(staging.appending(path: folder)) }
        try Disk.write(manifestData, to: staging.appending(path: PartPath.manifest)) {
            try step(.partlyWritten(PartPath.manifest))
        }
        if targetExists { Disk.copyAttributes(from: target, to: staging) }
        try Disk.flush(staging, completely: true)
        try step(.sealed)

        // 3. Read it back as if opening it, and compare.
        try options.inspectCopy?(staging)
        try validate(staging, written: written, manifest: manifestData, stillDamaged: stillDamaged)
        // The old file must still be the one this save started from.
        if let location { _ = try checkUnchanged(location) }
        try step(.validated)

        // 4. Exchange old and new.
        let before = self
        try Self.exchange(
            staging, of: project.id, with: target, targetExists: targetExists, options: options, step: step
        ) { old in
            // The very last moment: if someone else saved since the check above, their file goes back.
            if isSamePlace { _ = try before.checkUnchanged(old) }
        }
        location = target
        savedState = sha256(manifestData)
        format = newFormat
        owned = Set(parts.keys)
        damaged = stillDamaged
        entries = written
        newAssets = [:]
        newVersionFiles = [:]
        try step(.replaced)
    }

    /// Looks at the file on disk without trusting what was read earlier.
    private func checkUnchanged(_ url: URL) throws -> Listing {
        guard FileManager.default.fileExists(atPath: url.path) else { throw PackageError.fileIsGone }
        let listing = try Listing(url)
        guard let manifest = try? listing.data(PartPath.manifest), sha256(manifest) == savedState else {
            throw PackageError.changedOnDisk
        }
        for path in owned.union(damaged) {
            let data = try? listing.data(path)
            if data.map(sha256) != entries[path]?.fingerprint { throw PackageError.changedOnDisk }
        }
        return listing
    }

    private func validate(
        _ staging: URL, written: [String: Manifest.Entry], manifest: Data, stillDamaged: Set<String>
    ) throws {
        let copy = try Self.read(staging)
        var problems = copy.notices.compactMap { notice -> String? in
            switch notice.kind {
            case .changedOutside: notice.description
            case .damaged where !stillDamaged.contains(notice.path): notice.description
            default: nil
            }
        }
        if copy.savedState != sha256(manifest) { problems.append("the manifest reads differently") }
        if copy.access != .editable { problems.append("the copy cannot be edited") }
        if copy.project != project { problems.append("the project reads differently") }
        if copy.writing != writing { problems.append("the writing history reads differently") }
        for (path, entry) in written where copy.entries[path] != entry { problems.append("\(path) reads differently") }
        for name in newAssets.keys {
            let data = try Data(contentsOf: staging.appending(path: PartPath.asset(name)))
            if sha256(data) != name.fingerprint { problems.append("\(name) reads differently") }
        }
        if !problems.isEmpty { throw PackageError.didNotReadBack(problems) }
    }

    private static func exchange(
        _ staging: URL, of project: ProjectID, with target: URL, targetExists: Bool, options: SaveOptions,
        step: (SaveStep) throws -> Void, checkOld: (URL) throws -> Void
    ) throws {
        let folder = target.deletingLastPathComponent()
        guard targetExists else {
            try Disk.move(staging, to: target)
            try Disk.settle(target)
            return
        }
        if options.usesSwap, try Disk.swap(staging, target) {
            do {
                try checkOld(staging)
            } catch {
                _ = try Disk.swap(staging, target)
                throw error
            }
            // The old file is now in the temporary folder and goes away with it.
            try Disk.settle(target)
            return
        }
        // Without an exchange there is a moment with no file at the address. The old one waits beside it
        // under a hidden name, and opening or saving puts it back if the save never finished.
        let previous = folder.appending(path: "\(previousPrefix(for: target))\(UUID().uuidString)")
        do {
            try Disk.move(target, to: previous)
        } catch let error as CocoaError where error.isRefusal {
            guard let safeFolder = options.safeFolder else { throw error }
            return try exchange(
                staging, with: target, keeping: safeCopy(of: project, in: safeFolder), step: step, checkOld: checkOld
            )
        }
        do {
            try Disk.settle(previous)
            try step(.movedAside)
            try checkOld(previous)
            try Disk.move(staging, to: target)
        } catch {
            try Disk.move(previous, to: target)
            throw error
        }
        try Disk.settle(target)
        try? FileManager.default.removeItem(at: previous)
    }

    /// The way for a sandboxed app on such a drive. At every moment there is a complete file: the old one at
    /// the address, or the new one in the app's own folder, or the new one at the address.
    private static func exchange(
        _ staging: URL, with target: URL, keeping copy: URL, step: (SaveStep) throws -> Void,
        checkOld: (URL) throws -> Void
    ) throws {
        let files = FileManager.default
        let partial = copy.appendingPathExtension("partial")
        try files.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
        for leftover in [partial, copy] { try? files.removeItem(at: leftover) }
        defer { for leftover in [partial, copy] { try? files.removeItem(at: leftover) } }
        try files.copyItem(at: staging, to: partial)
        let listing = try Listing(partial)
        for path in listing.files + listing.folders { try Disk.flush(partial.appending(path: path)) }
        // Only a finished copy ever has the name that is looked for.
        try Disk.move(partial, to: copy)
        try Disk.settle(copy)

        let previous = staging.deletingLastPathComponent().appending(path: "previous", directoryHint: .isDirectory)
        try Disk.move(target, to: previous)
        do {
            try step(.movedAside)
            try checkOld(previous)
            try Disk.move(staging, to: target)
        } catch {
            try Disk.move(previous, to: target)
            throw error
        }
        try Disk.settle(target)
    }

    private static func safeCopy(of project: ProjectID, in folder: URL) -> URL {
        folder.appending(path: "\(project)", directoryHint: .isDirectory)
    }

    /// The finished file of a save that was stopped before it arrived. Only of interest when there is no file
    /// at the project's own address; otherwise that one is complete, and `forgetInterruptedSave` tidies up.
    public static func interruptedSave(of project: ProjectID, in safeFolder: URL) -> URL? {
        let copy = safeCopy(of: project, in: safeFolder)
        return (try? read(copy))?.access == .editable ? copy : nil
    }

    public static func forgetInterruptedSave(of project: ProjectID, in safeFolder: URL) {
        try? FileManager.default.removeItem(at: safeCopy(of: project, in: safeFolder))
    }

    private static func previousPrefix(for target: URL) -> String { ".\(target.lastPathComponent).previous-" }

    /// Puts the old file back if a save was stopped between taking it away and bringing in the new one.
    private static func finishInterruptedMove(to target: URL) throws {
        let files = FileManager.default
        let folder = target.deletingLastPathComponent()
        let prefix = previousPrefix(for: target)
        // A sandboxed app may not be allowed to look here. Then it also never left anything here.
        let names = ((try? files.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasPrefix(prefix) }
        guard !names.isEmpty else { return }
        if !files.fileExists(atPath: target.path) {
            let newest = names.map { folder.appending(path: $0) }
                .filter { (try? read($0).access) != nil }
                .max { modified($0) < modified($1) }
            if let newest { try Disk.move(newest, to: target) }
            return
        }
        // The new file is in place and complete, so the older state of the same project is no longer needed.
        // Any other project that waits here is somebody's work and stays.
        guard let current = try? read(target), current.access == .editable else { return }
        for name in names {
            let waiting = folder.appending(path: name)
            if (try? read(waiting).project.id) == current.project.id { try? files.removeItem(at: waiting) }
        }
    }

    private static func modified(_ url: URL) -> Date {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return attributes?[.modificationDate] as? Date ?? .distantPast
    }
}

// MARK: - Pictures

extension ProjectPackage {
    /// Adds a picture's file, exactly as it is. The same picture added twice is stored once.
    public mutating func addPicture(_ data: Data, fileExtension: String) throws -> AssetName {
        guard let name = AssetName(data: data, fileExtension: fileExtension) else { throw PackageError.noSuchPicture }
        keep(data, as: name)
        return name
    }

    private mutating func keep(_ data: Data, as name: AssetName) {
        if newAssets[name] != nil { return }
        let path = PartPath.asset(name)
        if let current = try? picture(name) {
            let mark = sha256(current)
            if mark == name.fingerprint { return }
            // The file under this name is damaged. The good one takes its place and it is set aside.
            entries[path] = Manifest.Entry(bytes: current.count, fingerprint: mark)
            damaged.insert(path)
        }
        newAssets[name] = data
    }

    public func picture(_ name: AssetName) throws -> Data {
        if let data = newAssets[name] { return data }
        guard let location, entries[PartPath.asset(name)] != nil else { throw PackageError.noSuchPicture }
        return try Data(contentsOf: location.appending(path: PartPath.asset(name)))
    }

    /// Pictures the text shows whose files are not there.
    public func missingPictures() -> Set<AssetName> {
        project.pictures.filter { newAssets[$0] == nil && entries[PartPath.asset($0)] == nil }
    }

    /// Reads every picture file and compares it with its name. Slower, so not part of opening.
    public func checkPictures() -> [Notice] {
        guard let location else { return [] }
        return entries.keys.sorted().compactMap { path in
            guard let name = PartPath.assetName(from: path) else { return nil }
            guard let data = try? Data(contentsOf: location.appending(path: path)) else {
                return Notice(.missing, path)
            }
            return sha256(data) == name.fingerprint ? nil : Notice(.damaged, path)
        }
    }

    package var unsavedPictures: [AssetName: Data] { newAssets }

    package mutating func restoreUnsavedPictures(_ pictures: [AssetName: Data]) {
        for (name, data) in pictures { keep(data, as: name) }
    }
}

extension ProjectSection {
    /// The files of the pictures in its text.
    public var assets: Set<AssetName> {
        blocks.reduce(into: []) { $1.inlines.collectAssets(into: &$0) }
    }
}

extension Project {
    /// Every picture the text shows.
    public var pictures: Set<AssetName> {
        sections.values.reduce(into: []) { $0.formUnion($1.assets) }
    }
}

// MARK: - Versions

/// The whole project as it was at one moment, kept inside the package under a name.
public struct ProjectVersion: Hashable, Sendable, Identifiable {
    public struct Reason: OpenName {
        public let name: ExactString
        public init(name: ExactString) { self.name = name }

        public static let author: Reason = "author"
        public static let beforeChange: Reason = "before-change"
        public static let beforeRestore: Reason = "before-restore"
    }

    public let id: VersionID
    public let name: ExactString
    public let reason: Reason
    public let created: Date
    /// Each part of the project and the fingerprint of its stored copy. Chapters that did not
    /// change between versions share one copy.
    package let parts: [String: String]
    package let extras: JSONObject

    fileprivate init(
        id: VersionID, name: ExactString, reason: Reason, created: Date, parts: [String: String]
    ) {
        self.id = id
        self.name = name
        self.reason = reason
        self.created = created
        self.parts = parts
        extras = JSONObject()
    }

    static func storedCopy(_ fingerprint: String) -> String {
        "\(PartPath.versionParts)\(fingerprint).json"
    }
}

extension ProjectVersion: Storable {
    public init(json: JSON, place: String) throws {
        var fields = try FieldReader(json, place: place)
        id = try fields.requiredIdentity("id")
        name = try fields.text("name") ?? ""
        reason = try fields.name("reason") ?? .author
        let date = try fields.requiredText("created").string
        guard let created = try? Date(date, strategy: .iso8601) else {
            throw FormatError(place: "\(place).created", reason: "is not a date")
        }
        self.created = created
        var parts: [String: String] = [:]
        for value in try fields.values("parts") {
            var part = try FieldReader(value, place: "\(place).parts")
            parts[try part.requiredText("path").string] = try part.requiredText("sha256").string
        }
        self.parts = parts
        extras = fields.rest
    }

    public var json: JSON {
        var fields = FieldWriter()
        fields.set("id", id)
        fields.set("name", text: name)
        fields.set("reason", name: reason)
        fields.set("created", .string(ExactString(created.formatted(.iso8601))))
        fields.set("parts", .array(parts.keys.sorted().map { path in
            var part = FieldWriter()
            part.set("path", .string(ExactString(path)))
            part.set("sha256", .string(ExactString(parts[path] ?? "")))
            return part.finish(JSONObject())
        }))
        return fields.finish(extras)
    }
}

extension ProjectPackage {
    /// Keeps the project as it is now. It reaches the disk with the next save.
    @discardableResult
    public mutating func keepVersion(
        named name: ExactString, reason: ProjectVersion.Reason = .author, at date: Date, ids: inout IdentityMaker
    ) -> ProjectVersion {
        var parts: [String: String] = [:]
        for (path, json) in ProjectParts.encode(project) {
            let data = json.data
            let mark = sha256(data)
            parts[path] = mark
            let copy = ProjectVersion.storedCopy(mark)
            if entries[copy]?.fingerprint != mark { newVersionFiles[copy] = data }
        }
        let whole = Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
        let version = ProjectVersion(id: ids.make(), name: name, reason: reason, created: whole, parts: parts)
        newVersionFiles[PartPath.version(version.id)] = version.json.data
        return version
    }

    func stored(_ path: String) throws -> Data {
        if let data = newVersionFiles[path] { return data }
        guard let location, entries[path] != nil else { throw PackageError.noSuchVersion }
        return try Data(contentsOf: location.appending(path: path))
    }

    /// Every version, oldest first. One that cannot be read is reported, never removed.
    public func versions() -> (versions: [ProjectVersion], notices: [Notice]) {
        var versions: [ProjectVersion] = [], notices: [Notice] = []
        let paths = Set(entries.keys).union(newVersionFiles.keys).filter {
            $0.hasPrefix(PartPath.versions) && !$0.hasPrefix(PartPath.versionParts) && $0.hasSuffix(".json")
        }
        for path in paths.sorted() {
            do {
                versions.append(try ProjectVersion(json: JSON(data: try stored(path)), place: path))
            } catch {
                notices.append(Notice(.damaged, path, detail: String(describing: error)))
            }
        }
        versions.sort { ($0.created, $0.id.description) < ($1.created, $1.id.description) }
        return (versions, notices)
    }

    /// The project as a version kept it. Parts of it that cannot be read are reported.
    public func project(in version: ProjectVersion) -> (project: Project, notices: [Notice]) {
        let parts = version.parts.mapValues { mark in
            Result<JSON, any Error> {
                let data = try stored(ProjectVersion.storedCopy(mark))
                guard sha256(data) == mark else {
                    throw FormatError(place: "version", reason: "a stored part was changed")
                }
                return try JSON(data: data)
            }
        }
        return ProjectParts.decode(parts, fallbackID: project.id)
    }

    /// Makes a change that touches much of the project, such as a rename.
    /// A named version is saved first. If that fails, the change does not happen.
    @discardableResult
    public mutating func makeLargeChange(
        named name: ExactString, reason: ProjectVersion.Reason = .beforeChange, at date: Date,
        ids: inout IdentityMaker, _ change: (inout Project, inout IdentityMaker) throws -> Void
    ) throws -> ProjectVersion {
        var copy = self
        let version = copy.keepVersion(named: name, reason: reason, at: date, ids: &ids)
        try copy.save()
        self = copy
        var changed = project
        try change(&changed, &ids)
        project = changed
        return version
    }

    /// Goes back to a version, after keeping the project as it is now.
    @discardableResult
    public mutating func restore(
        _ version: ProjectVersion, named name: ExactString, at date: Date, ids: inout IdentityMaker
    ) throws -> [Notice] {
        let (old, notices) = project(in: version)
        try makeLargeChange(named: name, reason: .beforeRestore, at: date, ids: &ids) { project, _ in
            project = old
        }
        return notices
    }
}
