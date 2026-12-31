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
        /// Unsaved writing on this Mac whose file is in no row of the list, by the name of its journal.
        case waiting(String)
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
    /// The section the author was last in, by the name the sidebar gives it. Nil when that is not known: the project
    /// was last worked on elsewhere, was never opened here, or the section is gone.
    public let lastSection: String?
    /// When it was last opened on this Mac.
    public let opened: Date?
    /// Where it is, or was when it was last seen. Nil without a name.
    public let url: URL?
    /// Set when it was found in a new place, until it is opened: where it was before.
    public let movedFrom: URL?
    public let state: State
    /// Another file in the list is the same project, so its place has to be shown to tell them apart.
    public internal(set) var hasTwin = false
    /// Writing that this Mac holds for it and that is not in its file.
    public internal(set) var unsaved: UnsavedWriting?

    /// Only writing that waits, with no file to look for in the list.
    public var isOnlyWriting: Bool { if case .waiting = id { true } else { false } }

    /// Whether the way to that writing is a copy, because its file can't be opened from here.
    public var opensCopy: Bool {
        guard let unsaved, unsaved.isReadable else { return false }
        return isOnlyWriting || isMissing
    }

    /// What the list is sorted by, latest first. Opening a book only to look at it is not working on it.
    public var lastWorkedOn: Date? { changed ?? opened }

    package init(
        id: ID, project: ProjectID?, title: String, author: String, form: FormID?, words: Int?, changed: Date?,
        lastSection: String?, opened: Date?, url: URL?, movedFrom: URL?, state: State, hasTwin: Bool = false,
        unsaved: UnsavedWriting? = nil
    ) {
        self.id = id
        self.project = project
        self.title = title
        self.author = author
        self.form = form
        self.words = words
        self.changed = changed
        self.lastSection = lastSection
        self.opened = opened
        self.url = url
        self.movedFrom = movedFrom
        self.state = state
        self.hasTwin = hasTwin
        self.unsaved = unsaved
    }

    /// A row for writing whose file is in no other.
    init(_ unsaved: UnsavedWriting) {
        let state: State, url: URL?
        switch unsaved.place {
        case .at(let place): (state, url) = LibraryLook.isInTrash(place) ? (.missing(.inTrash), place) : (.here, place)
        case .away: (state, url) = (.missing(.driveIsAway), unsaved.address)
        case .gone, .unsure: (state, url) = (.missing(.gone), unsaved.address)
        }
        self.init(
            id: .waiting(unsaved.id), project: unsaved.project, title: unsaved.title, author: "", form: nil, words: unsaved.words,
            changed: unsaved.changed, lastSection: nil, opened: nil, url: url, movedFrom: nil, state: state, unsaved: unsaved
        )
    }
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
    /// The file the author showed holds another project, called this.
    case isAnother(String)
    case cannotDownload(String)
    case cannotCopy(String)
}

/// What the library keeps about one file: how to find it again, and what it was when last seen.
struct LibraryEntry: Remembered, Hashable, Sendable {
    struct Details: Codable, Hashable, Sendable {
        var title = "", author = "", form = ""
        var words = 0
        var changed = Date.distantPast
        /// What each section is called, so that the last one can be named while the file is away.
        var sections: [String: String] = [:]
        /// The file these details were read from. While it is the same there is no need to read again.
        var stamp = ""
    }

    var project = ""
    var bookmark = Data()
    var path = ""
    var movedFrom: String?
    var opened: Date?
    var details: Details?
    /// The section the author was last in, here.
    var place: String?
    /// The state of the file after it was last opened or saved here. Empty if it never was.
    var noted = ""
    /// The file was changed since, so the author was somewhere else in it last.
    var isChangedElsewhere = false

    var lastSection: String? {
        noted.isEmpty || isChangedElsewhere ? nil : place.flatMap { details?.sections[$0] }
    }

    var url: URL { URL(filePath: path, directoryHint: .isDirectory) }

    static var usual: LibraryEntry { LibraryEntry() }
    static var usualParts: [String: any Encodable] { ["details": Details()] }
}
