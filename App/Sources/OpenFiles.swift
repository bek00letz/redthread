import AppKit

/// Which files were open, so the next launch can bring them back. Projects without a name need no entry.
///
/// A sandboxed app may only open a file again if it kept the permission it was given. That permission is a
/// bookmark, which also finds a file that was renamed or moved.
final class OpenFiles {
    struct Entry: Codable, Hashable {
        var project: String
        var name: String
        var bookmark: Data
    }

    private let file: URL
    private(set) var all: [Entry]

    init(folder: URL) {
        file = folder.appending(path: "Open.json")
        all = (try? JSONDecoder().decode([Entry].self, from: Data(contentsOf: file))) ?? []
    }

    /// Notes a file after opening it and after every save, because a save puts a new folder at the address.
    func note(_ url: URL, project: String) {
        guard let bookmark = try? url.bookmarkData(
            options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil
        ) else { return }
        let entry = Entry(project: project, name: url.deletingPathExtension().lastPathComponent, bookmark: bookmark)
        if let index = all.firstIndex(where: { $0.project == project }) { all[index] = entry } else { all.append(entry) }
        write()
    }

    func forget(_ project: String) {
        all.removeAll { $0.project == project }
        write()
    }

    /// Puts the list in the order the windows had, the one in front last.
    func note(_ documents: [ProjectDocument]) {
        let order = documents.compactMap { $0.session.map { "\($0.project.id)" } }
        all.sort { (order.firstIndex(of: $0.project) ?? -1) < (order.firstIndex(of: $1.project) ?? -1) }
        write()
    }

    func open(_ entry: Entry, then finish: @escaping ((any Error)?) -> Void) {
        var isStale = false
        do {
            let url = try URL(
                resolvingBookmarkData: entry.bookmark, options: .withSecurityScope, relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
            // Kept for as long as the app runs. The project is saved to this address again and again.
            _ = url.startAccessingSecurityScopedResource()
            guard FileManager.default.fileExists(atPath: url.path) else { throw missing(entry) }
            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in finish(error) }
        } catch {
            finish(missing(entry))
        }
    }

    private func missing(_ entry: Entry) -> any Error {
        MessageError(
            title: "“\(entry.name)” can’t be found",
            advice: "It may have been deleted, or be on a drive that isn’t connected. If you find it, open it from the File menu.",
            isMissing: true
        )
    }

    private func write() {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(all).write(to: file, options: .atomic)
    }
}
