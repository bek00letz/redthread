import Foundation
import ProjectFile
import ProjectModel
import Testing

/// Answers about what was concluded from words, in the file.
@Suite("Answers about conclusions")
struct ConclusionTests {
    private static let kinds: [Decision.Kind] = [.concludedFact, .concludedNotAbout, .concludedMisread, .concludedStillFits]

    @Test("They are written and read, and every other answer is written as it always was")
    func storage() throws {
        var ids = IdentityMaker.repeatable(9), project = try Samples.answered()
        let before = project.decisions.map { $0.json.data }
        #expect(!before.contains { String(decoding: $0, as: UTF8.self).contains("conclusions") })
        let words = project.decisions.first { $0.kind == .stillFits }!.passages
        project.addDecision(.concludedStillFits, passages: words, conclusions: ["short", ""], ids: &ids)
        let made = project.decisions.last!, read = try Decision(json: JSON(data: made.json.data), place: "test")
        #expect(read == made && read.conclusions == ["short", ""] && read.extras == JSONObject())
        #expect(project.decisions.dropLast().map { $0.json.data } == before)
    }

    @Test("Conclusions that can't be read cost nothing else, and stay in the file", arguments: ["\"short\"", "[\"short\", 3]", "[]", "null"])
    func unreadable(_ value: String) throws {
        let text = "{\"id\": \"\(UUID().uuidString.lowercased())\", \"kind\": \"concluded-misread\", \"conclusions\": \(value)}"
        let json = try JSON(data: Data(text.utf8)), decision = try Decision(json: json, place: "test")
        #expect(decision.conclusions.isEmpty && decision.json == json)
    }

    /// The same steps, once by this program and once by a 1.2 from before there were conclusions.
    @Test("A program that doesn't know them edits the book like this one does, and keeps them", arguments: 0..<4 as Range<UInt64>)
    func olderProgram(_ batch: UInt64) throws {
        for seed in (batch * 20)..<(batch * 20 + 20) {
            var start = try RandomSession(seed: 700_000 + seed)
            for _ in 0..<40 { try start.advance() }
            var project = start.project, ids = IdentityMaker.repeatable(900_000 + seed)
            let blocks = project.outline.all.compactMap { project.sections[$0] }.flatMap(\.blocks).filter { $0.length > 3 }.prefix(12)
            for (index, block) in blocks.enumerated() {
                let words = project.passage(in: block.id, 0..<block.length)!, kind = Self.kinds[index % 4], isPair = kind == .concludedStillFits
                project.addDecision(kind, passages: isPair ? [words, words] : [words], conclusions: isPair ? ["short", ""] : ["left-handed"], ids: &ids)
            }
            func read(_ parts: [String: JSON]) throws -> Project {
                let (project, notices) = ProjectParts.decode(try parts.mapValues { json in .success(try JSON(data: json.data)) }, fallbackID: start.project.id)
                #expect(notices == [], "seed \(seed)")
                return project
            }
            let hidden = OlderProgram.hide(ProjectParts.encode(project), after: 2)
            var older = try RandomSession(seed: seed, knowing: 2, with: read(hidden))
            var newer = try RandomSession(seed: seed, knowing: 2, with: project)
            #expect(older.project.decisions.allSatisfy { $0.conclusions.isEmpty })
            for _ in 0..<40 {
                try older.advance()
                try newer.advance()
            }
            let kept = try read(OlderProgram.reveal(ProjectParts.encode(older.project).merging(OlderProgram.unknownFiles(in: hidden)) { mine, _ in mine }))
            #expect(older.log == newer.log && kept == newer.project, "seed \(seed)")
        }
    }
}
