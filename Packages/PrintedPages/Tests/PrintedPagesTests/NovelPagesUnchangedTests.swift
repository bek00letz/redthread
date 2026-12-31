import BookSamples
import Foundation
import ProjectModel
import Testing
@testable import PrintedPages

/// The pages of a book without a script in it, as they were before scripts had pages of their own, and before a book could
/// have a page of script. A note in a note takes its language from the one around it since then, and nothing else changed:
/// that is why these books are either in one language, or have no notes in notes.
@MainActor @Suite struct NovelPagesUnchangedTests {
    static func fingerprint(_ form: FormID, _ kept: (Project) throws -> Project) throws -> String {
        var sum: UInt64 = 0xCBF2_9CE4_8422_2325
        func add(_ words: String) { for byte in words.utf8 { sum = (sum ^ UInt64(byte)) &* 0x100_0000_01B3 } }
        for seed in 500..<530 {
            var maker = RandomBook(seed: UInt64(seed))
            let project = try kept(maker.make(form).withoutScript())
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
        let one = try Self.fingerprint(form) { try $0.inOneLanguage() }, flat = try Self.fingerprint(form) { try $0.withoutNotesInNotes() }
        #expect(one == "d9b8ca57c7b65832", "In one language")
        #expect(flat == "e1bdfc40e01bbdb5", "Without notes in notes")
    }
}
