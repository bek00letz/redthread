import BookSamples
import Foundation
import ProjectModel
import Testing
@testable import PrintedPages

/// The pages of a book without a script in it, as they were before scripts had pages of their own, and before a book could
/// have a page of script.
@MainActor @Suite struct NovelPagesUnchangedTests {
    static func fingerprint(_ form: FormID) throws -> String {
        var sum: UInt64 = 0xCBF2_9CE4_8422_2325
        func add(_ words: String) { for byte in words.utf8 { sum = (sum ^ UInt64(byte)) &* 0x100_0000_01B3 } }
        for seed in 500..<530 {
            var maker = RandomBook(seed: UInt64(seed))
            let project = try maker.make(form).withoutScript()
            for design in [PageDesign.book(.a5), .manuscript(.letter)] {
                let book = try PrintedPages(project, design: design, pictures: RandomBook.picture)
                for page in book.pages {
                    add("page \(page.number ?? 0) \(page.kind)")
                    for line in page.lines { add("\(Int(line.x * 10)) \(Int(line.y * 10)) \(book.texts[line.text].words(line.range))") }
                }
            }
        }
        return String(sum, radix: 16)
    }

    @Test(arguments: [FormID.novel, .memoir, .essays, .verse]) func thePagesAreTheSame(_ form: FormID) throws {
        // Made on macOS 27 with these fonts. Others end a line elsewhere.
        try #require(try PrintedPages(Project(id: Book().project.id), design: .book(.a5)).font == "STIXTwoText Version 2.13 b171")
        let made = try Self.fingerprint(form)
        #expect(made == "e5a5e4b1608810d3")
    }
}

/// What the random book holds of scripts, as the kind of paragraph it would otherwise be.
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
