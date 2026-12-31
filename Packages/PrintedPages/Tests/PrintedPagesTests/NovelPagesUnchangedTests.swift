import BookSamples
import Foundation
import ProjectModel
import Testing
@testable import PrintedPages

/// The pages of everything that is no script, as they were before scripts had pages of their own.
@MainActor @Suite struct NovelPagesUnchangedTests {
    static func fingerprint(_ form: FormID) throws -> String {
        var sum: UInt64 = 0xCBF2_9CE4_8422_2325
        func add(_ words: String) { for byte in words.utf8 { sum = (sum ^ UInt64(byte)) &* 0x100_0000_01B3 } }
        for seed in 500..<530 {
            var maker = RandomBook(seed: UInt64(seed))
            let project = try maker.make(form)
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
        #expect(try Self.fingerprint(form) == "fe6af638d3ef0f11")
    }
}
