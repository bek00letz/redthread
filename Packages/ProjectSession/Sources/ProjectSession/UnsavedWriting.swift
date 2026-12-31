import Foundation
import ProjectModel

/// Writing that this Mac still holds and that is in no file. It waits in a journal until its own file is opened.
public struct UnsavedWriting: Hashable, Sendable, Identifiable {
    /// Where the file is now that it was written for.
    public enum Place: Hashable, Sendable {
        case at(URL)
        /// Its drive isn't connected.
        case away
        case gone
        /// The Mac doesn't say.
        case unsure
    }

    /// The name of its journal.
    public let id: String
    public let project: ProjectID
    /// Where the file was. Nil if that can't be read.
    public let address: URL?
    public let place: Place
    /// False if all of it was in the file when that was last saved. Then this Mac only still has the book.
    public let isNews: Bool
    public let isReadable: Bool
    public let title: String
    public let words: Int?
    public let changed: Date?

    package init(
        id: String, project: ProjectID, address: URL?, place: Place, isNews: Bool, isReadable: Bool, title: String, words: Int?, changed: Date?
    ) {
        self.id = id
        self.project = project
        self.address = address
        self.place = place
        self.isNews = isNews
        self.isReadable = isReadable
        self.title = title
        self.words = words
        self.changed = changed
    }

    var hasFile: Bool { address != nil }

    /// What its file was called.
    public var name: String {
        address?.deletingPathExtension().lastPathComponent ?? (title.isEmpty ? "Untitled" : title)
    }

    /// For the window of another file of the same project, where the author may expect it.
    public var explanation: String {
        switch place {
        case .away:
            let drive = address.map { Drive.root(of: $0.path) }.map { $0.split(separator: "/").last.map(String.init) ?? "" } ?? ""
            let place = drive.isEmpty ? "on a drive that isn’t connected" : "on \(Quoted.name(drive)), which isn’t connected"
            return "This Mac has unsaved writing for \(Quoted.name(name)) \(place). It’s kept until you open that file. You can also open a copy now."
        case .at(let url):
            let folder = Quoted.name(url.deletingLastPathComponent().lastPathComponent)
            return "This Mac has unsaved writing for the file that was here before and is in \(folder) now. It’s kept until you open that file. You can also open a copy now."
        case .gone, .unsure:
            return "This Mac has unsaved writing for another file, \(Quoted.name(name)). It’s kept. You can also open a copy now."
        }
    }
}
