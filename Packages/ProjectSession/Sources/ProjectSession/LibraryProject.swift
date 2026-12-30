import Foundation
import ProjectFile
import ProjectModel

/// One project in the library, as far as this Mac can tell without opening it.
public struct LibraryProject: Hashable, Sendable, Identifiable {
    /// Names one file, not one project: a copy made in the Finder is the same project in a second file.
    public enum ID: Hashable, Sendable {
        case file(UUID)
        /// Never given a name and place. It is among the app's own files.
        case unnamed(ProjectID)
    }

    public enum State: Hashable, Sendable {
        /// Not looked at since the app started. What is shown is from an earlier time.
        case notCheckedYet
        /// Ready to open.
        case here
        /// Ready to open, and has no name yet.
        case unnamed
        /// In iCloud. Opening it downloads it.
        case notDownloaded
        /// Made by a newer version of the app. It can be read, not changed.
        case newer(FormatVersion)
        case damaged(Damage)
        case missing(Missing)
        /// It is there, but the system or the drive gave an error, or it was being saved all the while.
        case notReadable
    }

    public enum Damage: Hashable, Sendable {
        /// This many parts cannot be read. The rest can be written in.
        case parts(Int)
        /// Its order, or the list of its files, is lost. The text can be read, not changed.
        case readOnly
        /// Nothing in it can be read as a project.
        case everything
    }

    public enum Missing: Hashable, Sendable {
        /// Deleted, or moved where this Mac cannot follow.
        case gone
        case driveIsAway
        case inTrash
        /// Another project is at its address now.
        case replaced
        /// The system no longer lets the app open it. The author has to choose it again.
        case notAllowed
    }

    public let id: ID
    /// Nil until the file could be read once.
    public let project: ProjectID?
    public let title: String
    public let author: String
    public let form: FormID?
    /// The words of the manuscript, without what is around it or not placed.
    public let words: Int?
    /// When the file was last saved, on any Mac.
    public let changed: Date?
    /// When it was last opened on this Mac.
    public let opened: Date?
    /// Where it is, or was when it was last seen. Nil without a name.
    public let url: URL?
    /// Set when it was found in a new place, until it is opened: where it was before.
    public let movedFrom: URL?
    public let state: State
    /// Another file in the list is the same project, so its place has to be shown to tell them apart.
    public internal(set) var hasTwin = false
}

/// Why something asked of the library did not happen. No file was touched.
public enum LibraryFailure: Error, Hashable, Sendable {
    case notInTheList
    /// A project without a name is only in the app, so it cannot leave the list and stay somewhere.
    case hasNoName
    case isOpen
    /// The file is no longer where the author was told it is.
    case isElsewhere(URL)
    case missing(LibraryProject.Missing)
    case notAProject
    case notReadable
    case cannotTrash(String)
}

/// What the library keeps about one file: how to find it again, and what it was when last seen.
struct LibraryEntry: Remembered, Hashable, Sendable {
    struct Details: Codable, Hashable, Sendable {
        var title = "", author = "", form = ""
        var words = 0
        var changed = Date.distantPast
        /// The file these details were read from. While it is the same there is no need to read again.
        var stamp = ""
    }

    var project = ""
    var bookmark = Data()
    var path = ""
    var movedFrom: String?
    var opened: Date?
    var details: Details?

    var url: URL { URL(filePath: path, directoryHint: .isDirectory) }

    static var usual: LibraryEntry { LibraryEntry() }
    static var usualParts: [String: any Encodable] { ["details": Details()] }
}
