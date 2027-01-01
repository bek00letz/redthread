import Foundation
import ProjectFile
import ProjectModel
import Testing

/// Thousands of reproducible sessions of random editing.
///
/// PROJECT_SEED=n replays one session. PROJECT_FIRST_SEED=n runs a different thousands.
@Suite("Random edits")
struct RandomEditTests {
    static let batches = 16
    static let sessionsPerBatch = 200
    static let steps = 40

    static let onlySeed = ProcessInfo.processInfo.environment["PROJECT_SEED"].flatMap { UInt64($0) }
    static let firstSeed = ProcessInfo.processInfo.environment["PROJECT_FIRST_SEED"].flatMap { UInt64($0) } ?? 0

    @Test("come back identical through the model, the attributed text and the disk", arguments: 0..<batches)
    func survive(_ batch: Int) throws {
        var seeds = (0..<UInt64(Self.sessionsPerBatch)).map {
            Self.firstSeed + UInt64(batch * Self.sessionsPerBatch) + $0
        }
        if let only = Self.onlySeed { seeds = batch == 0 ? [only] : [] }
        let folder = try TemporaryFolder()
        var failures = 0
        var counts: [String: Int] = [:]
        for seed in seeds {
            do {
                try counts.merge(Self.run(seed, in: folder), uniquingKeysWith: +)
            } catch {
                Issue.record("\(error)\n(seed \(seed))")
                print("FAILING SEED \(seed): \(error)")
                failures += 1
                if failures == 3 { return }
            }
        }
        if Self.onlySeed == nil {
            // Proof that the sessions really did all of this.
            for step in [
                "type", "delete", "cut", "set loose", "copy", "paste", "element", "mark", "kind of paragraph", "split scene",
                "join scene", "move scene", "describe scene", "duplicate scene", "add section", "split section",
                "join section", "move section", "duplicate section", "delete section", "describe section", "add item",
                "join items", "nest item", "add kind", "change kind", "remove kind", "assign kind", "decide", "undo", "redo",
                "add label", "change label", "remove label", "label", "target", "answer", "rename", "rename thread", "rename label",
                "pin", "move pins", "change pin", "unpin", "tie pins", "untie pins", "give pin", "take pin", "pins to the front",
            ] {
                #expect(counts[step, default: 0] > 10, "“\(step)” hardly ran")
            }
        }
    }

    /// One session, saved twice into the same file: once halfway, once at the end.
    static func run(_ seed: UInt64, in folder: TemporaryFolder) throws -> [String: Int] {
        var session = try RandomSession(seed: seed)
        let file = folder.file("Seed \(seed)")
        defer { try? FileManager.default.removeItem(at: file) }
        var package = ProjectPackage(project: session.project)
        for half in 0..<2 {
            for _ in 0..<(steps / 2) { try session.advance() }
            package.project = session.project
            package.writing = session.writing
            for data in session.pictures { _ = try package.addPicture(data, fileExtension: "png") }
            for data in session.pages { _ = try package.addPicture(data, fileExtension: "pdf") }
            try package.save(to: file)
            let opened = try ProjectPackage.open(file)
            guard opened.project == session.project else { throw session.failure("save \(half + 1) opened differently") }
            guard opened.writing == session.writing else { throw session.failure("the writing history opened differently") }
            guard opened.notices.isEmpty else { throw session.failure("save \(half + 1) opened with \(opened.notices)") }
            for picture in opened.project.pictures {
                guard try sha256(opened.picture(picture)) == picture.fingerprint else {
                    throw session.failure("a picture changed")
                }
            }
            package = opened
        }
        return session.counts
    }

    @Test("give the same result every time for the same seed")
    func repeatable() throws {
        var first = try RandomSession(seed: 77), second = try RandomSession(seed: 77)
        for _ in 0..<60 {
            try first.advance()
            try second.advance()
        }
        #expect(first.project == second.project)
        #expect(first.log == second.log)
        #expect(first.writing == second.writing)
    }

    @Test("are compared strictly: a differently spelled accent counts as a change")
    func strictness() {
        #expect("é" == "e\u{301}")
        #expect(ExactString("é") != ExactString("e\u{301}"))
        #expect(!sameBytes("é", "e\u{301}"))
        let id = BlockID(UUID())
        #expect(TextBlock(id: id, text: "é") != TextBlock(id: id, text: "e\u{301}"))
        #expect(Set([ExactString("é"), ExactString("e\u{301}")]).count == 2)
    }
}
