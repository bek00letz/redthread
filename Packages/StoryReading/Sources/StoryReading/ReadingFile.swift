import Foundation
import LanguageModels
import ProjectModel
import StoryFacts
import StoryMemory
import Synchronization

/// What is kept on this Mac between launches: the model's answers, and which identity each name was given.
///
/// It holds names and single words, no sentences. Passages are only there as fingerprints.
struct StoredReading: Codable, Equatable {
    /// Raise this when any part changes its meaning. Another version is not read, and the book is read again.
    static let currentVersion = 1

    var version = StoredReading.currentVersion
    var project: String
    var memory = ReadingCache()
    var facts = FactCache()
    var ties = TieCache()
    /// Questions the model can't answer, by fingerprint. They are not asked again until the words or the model change.
    var setAside: [String: ModelProblem] = [:]
    var isPaused = false

    init(project: ProjectID) { self.project = project.description }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(Int.self, forKey: .version)
        project = try container.decode(String.self, forKey: .project)
        memory = try container.decode(ReadingCache.self, forKey: .memory)
        facts = try container.decode(FactCache.self, forKey: .facts)
        // Older builds asked nothing about ties. They read a file that has some, and leave them out.
        ties = try container.decodeIfPresent(TieCache.self, forKey: .ties) ?? TieCache()
        setAside = try container.decode([String: ModelProblem].self, forKey: .setAside)
        isPaused = try container.decode(Bool.self, forKey: .isPaused)
    }
}

/// Keeps it in one file. Nothing here runs on the main thread, and closing never waits for a reading that is under way.
final class ReadingFile: Sendable {
    private struct State {
        var stored: StoredReading?
        var written: StoredReading?
        var isClosed = false
    }

    private let url: URL
    private let project: ProjectID
    private let state = Mutex(State())

    init(_ url: URL, project: ProjectID) {
        self.url = url
        self.project = project
    }

    /// What is known. A file that is missing, damaged, of another version or about another project counts as nothing.
    var stored: StoredReading { state.withLock { load(&$0) } }

    func change(_ body: @Sendable (inout StoredReading) -> Void) {
        state.withLock { state in
            var stored = load(&state)
            body(&stored)
            state.stored = stored
        }
    }

    /// Writes what is new. Not being able to costs time at the next launch, so it is no reason to trouble the author.
    /// - Parameter isLast: the project closes. Nothing is written after that, so whoever removes the file is the last.
    func save(isLast: Bool = false) {
        state.withLock { state in
            defer { if isLast { state.isClosed = true } }
            guard !state.isClosed, let stored = state.stored, stored != state.written else { return }
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try JSONEncoder().encode(stored).write(to: url, options: .atomic)
                state.written = stored
            } catch {}
        }
    }

    /// Writes nothing any more. For tests.
    func abandon() { state.withLock { $0.isClosed = true } }

    private func load(_ state: inout State) -> StoredReading {
        if let stored = state.stored { return stored }
        var result = StoredReading(project: project)
        if let data = try? Data(contentsOf: url), let found = try? JSONDecoder().decode(StoredReading.self, from: data),
           found.version == StoredReading.currentVersion, found.project == result.project {
            result = found
            state.written = found
        }
        state.stored = result
        return result
    }
}
