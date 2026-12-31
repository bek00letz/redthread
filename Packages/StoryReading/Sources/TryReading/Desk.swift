import Foundation
import ProjectFile
import ProjectModel
import ProjectSession
import StoryReading

/// Working folders of their own, so nothing touches the app's.
final class Desk {
    let url = FileManager.default.temporaryDirectory.appending(path: "reading-\(UUID().uuidString)", directoryHint: .isDirectory)
    lazy var folders = WorkFolders(root: url.appending(path: "Work", directoryHint: .isDirectory), fileExtension: "project")

    deinit { try? FileManager.default.removeItem(at: url) }

    @MainActor func open(_ project: Project) throws -> ProjectSession {
        let place = url.appending(path: "Book.project", directoryHint: .isDirectory)
        if !FileManager.default.fileExists(atPath: place.path) {
            try FileManager.default.createDirectory(at: folders.root, withIntermediateDirectories: true)
            var package = ProjectPackage(project: project)
            try package.save(to: place)
        }
        return ProjectSession(try OpenedProject.open(place, folders: folders))
    }
}

struct AnyMoment: ReadingConditions {
    var waiting: Waiting? { nil }
}

@MainActor func wait(until isTrue: () -> Bool) async throws {
    while !isTrue() { try await Task.sleep(for: .milliseconds(2)) }
}

extension Duration {
    var inMilliseconds: Double { self / .milliseconds(1) }
}
