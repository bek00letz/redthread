import Foundation
import ProjectModel

/// The end of what this Mac remembers of reading a project (`WorkFolders.reading`). It holds names from the text, so it
/// goes with the project, and also what a helper writes there that was still at work when the project was closed.
@MainActor
enum Readings {
    /// Helpers that took longer than closing waits, by the file they write.
    private static var late: [URL: Task<Void, Never>] = [:]
    private static var unwanted: Set<URL> = []

    static func note(late task: Task<Void, Never>, for id: ProjectID, in folders: WorkFolders) {
        let file = folders.reading(id), earlier = late[file]
        let all = Task {
            await earlier?.value
            await task.value
        }
        late[file] = all
        Task {
            await all.value
            if unwanted.contains(file) { try? FileManager.default.removeItem(at: file) }
            // Unless another one is late by now.
            if late[file] == all {
                late[file] = nil
                unwanted.remove(file)
            }
        }
    }

    /// The author threw the project away.
    static func forget(_ id: ProjectID, in folders: WorkFolders) {
        let file = folders.reading(id)
        for one in [file, folders.files(id)] { try? FileManager.default.removeItem(at: one) }
        if late[file] != nil { unwanted.insert(file) }
    }

    /// It is open again, for example because the author took it out of the Trash.
    static func isWanted(_ id: ProjectID, in folders: WorkFolders) { unwanted.remove(folders.reading(id)) }
}
