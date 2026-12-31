import Foundation
import ProjectModel
import Testing
@testable import WordFiles

/// The Word file of a book without a script in it, as it was before scripts had capitals and brackets in theirs, and before a
/// book could have a page of script.
@Suite struct NovelFileUnchangedTests {
    static func fingerprint() throws -> (sum: String, projects: Int) {
        var sum: UInt64 = 0xCBF2_9CE4_8422_2325, projects = 0
        for seed in 7000..<7080 {
            var maker = RandomProject(seed: UInt64(seed))
            let project = try maker.make().withoutScript(), pictures = maker.pictures
            if [FormID.screenplay, .stagePlay].contains(project.form) { continue }
            projects += 1
            let file = try ZipReader(WordExport.make(from: project, options: .init(page: .a4)) { pictures[$0]! }.data, limits: .standard)
            for name in ["word/document.xml", "word/footnotes.xml", "word/styles.xml"] {
                for byte in try file.read(name, limit: 1 << 24) ?? Data() { sum = (sum ^ UInt64(byte)) &* 0x100_0000_01B3 }
            }
        }
        return (String(sum, radix: 16), projects)
    }

    @Test func theFileIsTheSame() throws {
        let made = try Self.fingerprint()
        #expect(made.projects > 40)
        #expect(made.sum == "2792d8b9c10cb127")
    }
}

/// What the random project holds of scripts, as the kind of paragraph it would otherwise be.
private extension Project {
    func withoutScript() throws -> Project {
        let script: Set<BlockKind> = [.sceneHeading, .action, .cue, .dialogue, .parenthetical, .transition, .stageDirection]
        func plain(_ blocks: [TextBlock]) -> [TextBlock] {
            blocks.map { block in
                var header = block.header
                if script.contains(header.kind) { header.kind = .paragraph }
                let inlines = block.inlines.map { inline -> Inline in
                    switch inline {
                    case .footnote(let note): return .footnote(Footnote(id: note.id, content: plain(note.content)))
                    case .picture(var picture):
                        picture.caption = plain(picture.caption)
                        return .picture(picture)
                    default: return inline
                    }
                }
                return TextBlock(header: header, inlines: inlines)
            }
        }
        var project = self
        for section in sections.values {
            try project.setSection(ProjectSection(
                header: section.header, opening: plain(section.opening), scenes: section.scenes.map { ProjectScene(header: $0.header, blocks: plain($0.blocks)) }
            ))
        }
        return project
    }
}
