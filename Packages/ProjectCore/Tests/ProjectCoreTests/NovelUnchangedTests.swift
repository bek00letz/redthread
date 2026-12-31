import CryptoKit
import Foundation
import ProjectFile
import ProjectModel
import Testing

/// Scripts brought rules of their own for Return, for headings and for what stands below a line. A book meets them only in
/// a page of script inside it.
@Suite("Writing a book is what it was before scripts")
struct NovelUnchangedTests {
    /// What this same session wrote with the build before books could have a page of script (36a6096c), as a fingerprint of the
    /// files. That one wrote what the build before scripts did (12875e55), also with lines of a script among them.
    static let before: [(form: FormID, files: String)] = [
        (.novel, "b1621bcd1b70d95a"), (.memoir, "d9eea9413e7acf41"), (.storyCollection, "cb98213d89c8b91d"), (.essays, "56e63999bc3f2df3"), (.verse, "0d455d99d7fdf6c4"),
    ]

    @Test("The same keys leave the same files", arguments: before)
    func sameFiles(_ form: FormID, _ files: String) throws {
        let made = try Self.session(form)
        #expect(made == files)
    }

    /// Two thousand keys and commands, every one decided by the seed.
    static func session(_ form: FormID) throws -> String {
        var project = try #require(try Samples.make(form)), ids = IdentityMaker.repeatable(41), dice = RepeatableGenerator(seed: 42)
        let kinds: [BlockKind] = [.quote, .letter, .epigraph, .verse, .heading, "margin-note"]
        let rules = ProjectForm.named(form)
        // The row for a page of script came later. Everything else is chosen as it was then.
        let elements = rules.elements.filter { $0.kind != .action }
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
            case 9: try project.set(elements.randomElement(using: &dice)!, range, in: id, &ids)
            case 10:
                // As pasted, or typed in a newer version.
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
        let script: Set<BlockKind> = [.sceneHeading, .action, .cue, .dialogue, .parenthetical, .transition, .stageDirection]
        #expect(!project.sections.values.contains { $0.blocks.contains { script.contains($0.kind) } })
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
