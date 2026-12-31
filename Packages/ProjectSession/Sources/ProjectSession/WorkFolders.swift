import Foundation
import ProjectModel

/// Where the app keeps its own working files on this Mac. None of it is ever inside a project.
public struct WorkFolders: Sendable, Hashable {
    public let root: URL
    /// The ending of a project's file name. It comes from the app's configuration.
    public let fileExtension: String

    /// Where a project goes that the author throws away.
    public let trash: Trash

    public enum Trash: Hashable, Sendable {
        /// The one in the Dock, where the author can take it out again.
        case system
        case folder(URL)
    }

    /// - Parameter trash: the app says `system`. Without it nothing leaves the working folder.
    public init(root: URL, fileExtension: String, trash: Trash? = nil) {
        self.root = root
        self.fileExtension = fileExtension
        self.trash = trash ?? .folder(root.appending(path: "Thrown away", directoryHint: .isDirectory))
    }

    /// Journals that are damaged, whole, until the author has no more use for them.
    var setAside: URL { root.appending(path: "Set aside", directoryHint: .isDirectory) }

    @Sendable func throwAway(_ url: URL) throws {
        switch trash {
        case .system: try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        case .folder(let folder):
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: url, to: folder.appending(path: "\(UUID().uuidString) \(url.lastPathComponent)"))
        }
    }

    /// Writing that was not saved before a crash.
    var journals: URL { root.appending(path: "Journals", directoryHint: .isDirectory) }
    /// Projects the author has not named yet. Each has a folder of its own.
    var drafts: URL { root.appending(path: "Drafts", directoryHint: .isDirectory) }
    /// Where the author was in each project.
    var places: URL { root.appending(path: "Places", directoryHint: .isDirectory) }

    /// Which projects this Mac knows, one small file for each. Losing it loses only the list.
    var library: URL { root.appending(path: "Library", directoryHint: .isDirectory) }

    /// Finished files on their way to a drive that cannot exchange two folders in one step.
    var arriving: URL { root.appending(path: "Arriving", directoryHint: .isDirectory) }

    /// What is remembered about the files projects were made from, one folder for each project.
    var arrivals: URL { root.appending(path: "Arrivals", directoryHint: .isDirectory) }

    /// Notes about where a project came from, such as what did not come across. They belong to this Mac, and go
    /// when the author throws an unnamed project away.
    public func arrival(_ id: ProjectID) -> URL { arrivals.appending(path: "\(id)", directoryHint: .isDirectory) }

    /// What was found by reading each project, so it need not be read again.
    var readings: URL { root.appending(path: "Readings", directoryHint: .isDirectory) }

    /// What this Mac remembers of reading a project. Losing it costs time and nothing else. It holds names from the
    /// text, so it goes when the author throws the project away, with a name or without.
    public func reading(_ id: ProjectID) -> URL { readings.appending(path: "\(id).json") }

    func draftFolder(_ id: ProjectID) -> URL { drafts.appending(path: "\(id)", directoryHint: .isDirectory) }

    func draftFile(_ id: ProjectID) -> URL {
        draftFolder(id).appending(path: "Draft.\(fileExtension)", directoryHint: .isDirectory)
    }

    func place(_ id: ProjectID) -> URL { places.appending(path: "\(id).json") }

    /// Removes everything this Mac keeps about a project without a name, once its text is in the Trash, in a file of
    /// its own, or there never was any.
    func forgetUnnamed(_ id: ProjectID) {
        for leftover in [draftFolder(id), place(id), arrival(id), reading(id)] { try? FileManager.default.removeItem(at: leftover) }
    }

    /// Clears away what an earlier launch left empty.
    public func tidy() { JournalClaims.tidy(self) }

    /// Projects whose file is gone while this Mac still holds writing that never reached it, with the name the file had.
    /// `OpenedProject.openMissing` brings them back.
    public func strandedProjects() -> [(id: ProjectID, name: String)] { JournalClaims.stranded(in: self) }

    /// Every project that was never given a name and place, oldest first.
    public func unnamedProjects() -> [ProjectID] {
        let folders = (try? FileManager.default.contentsOfDirectory(
            at: drafts, includingPropertiesForKeys: [.creationDateKey]
        )) ?? []
        return folders.compactMap { folder -> (ProjectID, Date)? in
            guard let id = ProjectID(folder.lastPathComponent) else { return nil }
            let created = try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate
            return (id, created ?? .distantPast)
        }
        .sorted { ($0.1, $0.0.description) < ($1.1, $1.0.description) }
        .map(\.0)
    }
}
