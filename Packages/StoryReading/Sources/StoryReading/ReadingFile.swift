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
    /// What a model that read whole chapters said about people and places.
    var said = SaidFactCache()
    /// Questions the model can't answer, by fingerprint. They are not asked again until the words or the model change.
    var setAside: [String: ModelProblem] = [:]
    var isPaused = false
    /// Who gave the answers above. Nil as long as there was only one model, whose name stands with its answers.
    var askers: Askers?
    /// What other models said, so that going back to one asks and pays nothing twice. An older build leaves it out.
    var earlier: Earlier?

    /// The fingerprints of whoever is asked, for each job.
    struct Askers: Codable, Hashable { var names: String?, phrases: String?, ties: String?, facts: String? }

    struct Earlier: Codable, Equatable {
        var names: [String: ReadingCache.Answers] = [:], phrases: [String: FactCache] = [:], ties: [String: TieCache] = [:]
        var setAside: [String: ModelProblem] = [:]
        /// Nil in files of older builds, which are worth reading all the same.
        var said: [String: SaidFactCache]?
    }

    init(project: ProjectID) { self.project = project.description }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(Int.self, forKey: .version)
        project = try container.decode(String.self, forKey: .project)
        memory = try container.decode(ReadingCache.self, forKey: .memory)
        facts = try container.decode(FactCache.self, forKey: .facts)
        // Older builds asked nothing about ties or whole chapters. They read a file that has some, and leave them out.
        ties = try container.decodeIfPresent(TieCache.self, forKey: .ties) ?? TieCache()
        said = try container.decodeIfPresent(SaidFactCache.self, forKey: .said) ?? SaidFactCache()
        setAside = try container.decode([String: ModelProblem].self, forKey: .setAside)
        isPaused = try container.decode(Bool.self, forKey: .isPaused)
        // Not worth losing the rest for.
        askers = try? container.decodeIfPresent(Askers.self, forKey: .askers)
        earlier = try? container.decodeIfPresent(Earlier.self, forKey: .earlier)
    }

    /// Whoever is asked now.
    var current: Askers {
        askers ?? Askers(names: memory.said.asker, phrases: facts.sorter.isEmpty ? nil : facts.sorter)
    }

    /// Other models are asked from now on. What the ones before said is put beside, and what the new ones said earlier comes
    /// back. Where nobody is asked any more, the answers stay.
    mutating func turn(to new: Askers) {
        let old = current
        var earlier = self.earlier ?? Earlier()
        if let name = new.names, let before = old.names, name != before {
            earlier.names[before] = memory.said
            if let back = earlier.names.removeValue(forKey: name) { memory.bringBack(back) }
        }
        if let name = new.phrases, let before = old.phrases, name != before {
            earlier.phrases[before] = facts
            // The others stay in sight until this one is asked, which `FactReader` sees to.
            if let back = earlier.phrases.removeValue(forKey: name) { facts.bringBack(back) }
        }
        if let name = new.ties, let before = old.ties, name != before {
            earlier.ties[before] = ties
            if let back = earlier.ties.removeValue(forKey: name) { ties.bringBack(back) }
        }
        if let name = new.facts, let before = old.facts, name != before {
            earlier.said = (earlier.said ?? [:]).merging([before: said]) { $1 }
            if let back = earlier.said?.removeValue(forKey: name) { said.bringBack(back) }
        }
        let now = Askers(names: new.names ?? old.names, phrases: new.phrases ?? old.phrases, ties: new.ties ?? old.ties, facts: new.facts ?? old.facts)
        if now != old {
            // They are by question and model, so the ones of others do no harm. What isn't open is left out of `setAside` soon.
            earlier.setAside.merge(setAside) { $1 }
            setAside.merge(earlier.setAside) { $1 }
        }
        self.earlier = earlier == Earlier() ? nil : earlier
        askers = self.earlier == nil && now.ties == nil && now.facts == nil ? nil : now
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
