import CryptoKit
import Foundation
import ProjectFile
import ProjectModel
import Testing

/// Scripts brought rules of their own for Return, for headings and for what stands below a line. A book has none of them.
@Suite("Writing a book is what it was before scripts")
struct NovelUnchangedTests {
    /// What this same session wrote with the build before scripts (12875e55), as a fingerprint of the files.
    static let before: [(form: FormID, files: String)] = [
        (.novel, "4ff4951d046d7889"), (.memoir, "689cd03500c9f835"), (.storyCollection, "00e9d58d8e0f4718"), (.essays, "3a8774bd589e64ca"), (.verse, "db00ee0901483e51"),
    ]

    @Test("The same keys leave the same files, also with lines of a script among them", arguments: before)
    func sameFiles(_ form: FormID, _ files: String) throws {
        #expect(try Self.session(form) == files)
    }

    /// Two thousand keys and commands, every one decided by the seed.
    static func session(_ form: FormID) throws -> String {
        var project = try #require(try Samples.make(form)), ids = IdentityMaker.repeatable(41), dice = RepeatableGenerator(seed: 42)
        let kinds: [BlockKind] = [.sceneHeading, .action, .cue, .dialogue, .parenthetical, .transition, .stageDirection]
        let rules = ProjectForm.named(form)
        for step in 0..<2000 {
            let all = project.outline.all, id = all[Int.random(in: 0..<all.count, using: &dice)]
            guard let section = project.sections[id] else { continue }
            let at = section.safePosition(Int.random(in: 0..<max(1, section.length), using: &dice))
            let end = section.safePosition(min(section.length - 1, at + Int.random(in: 0...12, using: &dice)))
            let range = min(at, end)..<max(at, end)
            switch Int.random(in: 0..<14, using: &dice) {
            case 0...3: try project.type(["int.", "(", ")", "salt ", "***", "a"].randomElement(using: &dice)!, replacing: at..<at, in: id, ids: &ids)
            case 4, 5: try project.type("", replacing: range, in: id, ids: &ids)
            case 6...8: try project.splitBlock(at: at, in: id, ids: &ids)
            case 9: try project.set(rules.elements.randomElement(using: &dice)!, range, in: id, &ids)
            case 10:
                // As pasted from a script, or typed in a newer version.
                let block = section.location(at: at).block
                let kind = kinds.randomElement(using: &dice)!
                try project.updateBlock(block, in: id) { $0.kind = kind }
            case 11: try project.paste(project.copy(range, in: id), replacing: at..<at, in: id, ids: &ids)
            case 12 where !section.scenes.isEmpty: try project.splitScene(at: at, in: id, ids: &ids)
            case 13 where step % 40 == 0: try project.addSection(role: rules.bodyRoles[0], ids: &ids)
            default: break
            }
        }
        #expect(project.problems() == [])
        var hash = SHA256()
        for (path, json) in ProjectParts.encode(project).sorted(by: { "\($0.key)" < "\($1.key)" }) {
            hash.update(data: Data("\(path)".utf8))
            hash.update(data: json.data)
        }
        return hash.finalize().prefix(8).map { String(format: "%02x", $0) }.joined()
    }
}

private extension Project {
    mutating func set(_ element: ProjectForm.TextElement, _ range: Range<Int>, in id: SectionID, _ ids: inout IdentityMaker) throws {
        try setElement(element, range, in: id, ids: &ids)
    }
}
