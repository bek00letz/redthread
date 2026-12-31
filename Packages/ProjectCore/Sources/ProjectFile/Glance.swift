import Darwin
import Foundation
import ProjectModel

/// A project read only to say what it is, for a list of projects.
///
/// Looking claims no journal, repairs no file, and downloads nothing: whatever is not on this Mac stays where it is.
public struct ProjectGlance: Sendable {
    public enum Failure: Error, Hashable, Sendable {
        case nothingThere
        /// At least part of it is only in iCloud.
        case notDownloaded
        case notAProject
        /// It was being written the whole time. Looking again later will work.
        case keepsChanging
    }

    /// The text and the outline. Pictures and versions are not read.
    public let project: Project
    /// Which project it is. Nil if both files that say so are damaged.
    public let identity: ProjectID?
    /// Whether its title, author and order could be read.
    public let hasDetails: Bool
    public let access: ProjectPackage.Access
    /// Parts of it that are damaged or missing. Everything else can be used.
    public let unreadable: [String]
    /// When it was last saved.
    public let changed: Date
    /// Tells whether the files are still the ones that were read, without reading them again.
    public let stamp: String

    /// - Parameter known: the stamp of an earlier look.
    /// - Returns: nil if nothing changed since that look.
    public static func look(at url: URL, unless known: String? = nil) throws -> ProjectGlance? {
        try look(at: url, unless: known) { $0.st_flags & UInt32(SF_DATALESS) != 0 }
    }

    /// The stamp the files have right now, without reading any. Nil if they are not all here.
    public static func stamp(of url: URL) -> String? {
        withoutDownloading { try? Survey(url) { $0.st_flags & UInt32(SF_DATALESS) != 0 }.stamp }
    }

    /// Which project a file is, without reading its text or fetching it from iCloud. Nil if nothing in it can say so now.
    public static func identity(at url: URL) -> ProjectID? {
        withoutDownloading {
            func json(_ path: String) -> JSON? { (try? Data(contentsOf: url.appending(path: path))).flatMap { try? JSON(data: $0) } }
            if let list = json(PartPath.manifest).flatMap({ try? Manifest(json: $0) }) { return list.project }
            guard let part = json(PartPath.project), var fields = try? FieldReader(part, place: "project") else { return nil }
            return try? fields.requiredIdentity("id")
        }
    }

    package static func look(
        at url: URL, unless known: String?, reading: () -> Void = {}, isElsewhere: (stat) -> Bool
    ) throws -> ProjectGlance? {
        try withoutDownloading {
            for attempt in 0..<4 {
                // A save puts a new folder in the place of the old one. Wait for it to finish.
                if attempt > 0 { usleep(50_000) }
                let before: Survey
                do {
                    before = try Survey(url, isElsewhere: isElsewhere)
                } catch Failure.nothingThere where attempt < 3 {
                    continue
                }
                if before.stamp == known { return nil }
                var contents = before.files.mapValues { file in Result { try Data(contentsOf: file) } }
                reading()
                let after = try? Survey(url, isElsewhere: isElsewhere)
                guard after?.stamp == before.stamp else { continue }
                for case .failure(let error) in contents.values where isRefusedDownload(error) {
                    throw Failure.notDownloaded
                }
                return try ProjectGlance(manifest: contents.removeValue(forKey: PartPath.manifest), parts: contents, survey: before)
            }
            throw Failure.keepsChanging
        }
    }

    private init(manifest: Result<Data, any Error>?, parts: [String: Result<Data, any Error>], survey: Survey) throws {
        guard manifest != nil || !parts.isEmpty else { throw Failure.notAProject }
        // Not being allowed to read, or a drive that fails, says nothing about what is in the file.
        if case .failure(let error)? = manifest { throw error }
        for case .failure(let error) in parts.values { throw error }

        let read = try? manifest.map { data in try Manifest(json: JSON(data: data.get())) }
        let decoded = ProjectParts.decode(
            parts.mapValues { data in Result { try JSON(data: data.get()) } }, fallbackID: read?.project ?? ProjectID(UUID())
        )
        let bad = decoded.notices.filter { $0.kind == .damaged || $0.kind == .missing }.map(\.path)
        if let format = read?.format, format.major > FormatVersion.current.major {
            access = .readOnly(.newerFormat(format))
        } else if read == nil {
            access = .readOnly(.unreadableManifest)
        } else if bad.contains(PartPath.project) {
            access = .readOnly(.unreadableProject)
        } else {
            access = .editable
        }
        project = decoded.project
        hasDetails = !bad.contains(PartPath.project)
        identity = hasDetails ? decoded.project.id : read?.project
        unreadable = bad
        changed = survey.changed
        stamp = survey.stamp
    }

    /// Reading a file that is only in iCloud then fails at once instead of fetching it.
    private static func withoutDownloading<Result>(_ body: () throws -> Result) rethrows -> Result {
        let kind = IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, scope = IOPOL_SCOPE_THREAD
        let usual = getiopolicy_np(kind, scope)
        setiopolicy_np(kind, scope, IOPOL_MATERIALIZE_DATALESS_FILES_OFF)
        defer { setiopolicy_np(kind, scope, usual) }
        return try body()
    }

    private static func isRefusedDownload(_ error: any Error) -> Bool {
        let cause = (error as NSError).userInfo[NSUnderlyingErrorKey] as? NSError
        return cause?.domain == NSPOSIXErrorDomain && cause?.code == Int(EDEADLK)
    }
}

/// The files that hold a project's text, and how each of them is, without opening any.
private struct Survey {
    private(set) var files: [String: URL] = [:]
    private(set) var changed = Date.distantPast
    private(set) var stamp = ""

    init(_ root: URL, isElsewhere: (stat) -> Bool) throws {
        func look(_ url: URL) throws -> stat? {
            var found = stat()
            guard lstat(url.path, &found) == 0 else {
                if errno == ENOENT || errno == ENOTDIR { return nil }
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            if isElsewhere(found) { throw ProjectGlance.Failure.notDownloaded }
            return found
        }
        func isFolder(_ found: stat) -> Bool { found.st_mode & S_IFMT == S_IFDIR }

        guard let found = try look(root) else { throw ProjectGlance.Failure.nothingThere }
        guard isFolder(found) else { throw ProjectGlance.Failure.notAProject }
        var marks = ["\(found.st_ino)"]
        changed = Date(timeIntervalSince1970: TimeInterval(found.st_mtimespec.tv_sec))
        var paths = [PartPath.manifest, PartPath.project, PartPath.story, PartPath.decisions, PartPath.board]
        let sections = root.appending(path: PartPath.sections, directoryHint: .isDirectory)
        if let found = try look(sections), isFolder(found) {
            paths += try FileManager.default.contentsOfDirectory(atPath: sections.path).sorted()
                .map { PartPath.sections + $0 }.filter { PartPath.section(from: $0) != nil }
        }
        for path in paths {
            let url = root.appending(path: path)
            guard let found = try look(url), found.st_mode & S_IFMT == S_IFREG else { continue }
            // Permission can go without the file changing, so it is asked every time.
            guard access(url.path, R_OK) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EACCES) }
            files[path] = url
            let time = found.st_mtimespec
            marks.append("\(path) \(found.st_ino) \(found.st_size) \(time.tv_sec).\(time.tv_nsec)")
            if path == PartPath.manifest { changed = Date(timeIntervalSince1970: TimeInterval(time.tv_sec)) }
        }
        stamp = sha256(Data(marks.joined(separator: "\n").utf8))
    }
}
