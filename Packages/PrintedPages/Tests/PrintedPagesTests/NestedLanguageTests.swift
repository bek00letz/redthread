import BookSamples
import Foundation
import PDFKit
import ProjectModel
import Testing
@testable import PrintedPages

/// A note, a caption and everything inside them speak the language of what is right around them, unless they name their own.
@MainActor @Suite struct NestedLanguageTests {
    @Test func everyNestedTextHasTheLanguageAroundIt() throws {
        let book = try Book.withNestedNotes(), pages = try PrintedPages(book.project, design: .book(.a5), pictures: RandomBook.picture)
        for words in Book.nested {
            let capitals = words.uppercased(with: Book.turkish), text = try #require(pages.texts.first { $0.letters.contains(capitals) }, "\(words)")
            #expect(text.language == "tr" && text.runs.allSatisfy { $0.look.language == "tr" }, "\(words)")
        }
        #expect(pages.texts.contains { $0.letters.contains("INSIDE") && $0.language == "en" }, "What follows is in English again")
    }

    @Test func soDoesThePDF() throws {
        let book = try Book.withNestedNotes(), pages = try PrintedPages(book.project, design: .book(.a5), pictures: RandomBook.picture)
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        try pages.writePDF(to: url)
        let words = try #require(PDFDocument(url: url)?.string).precomposedStringWithCanonicalMapping
        for nested in Book.nested { #expect(words.contains(nested.uppercased(with: Book.turkish)), "\(nested)") }
        #expect(words.contains("INSIDE"))
    }

    /// Saying it changes nothing, so it was right without.
    @Test func namingItChangesNoPage() throws {
        for seed in 700..<760 {
            var maker = RandomBook(seed: UInt64(seed))
            let project = try maker.make(.novel), design = seed.isMultiple(of: 2) ? PageDesign.book(.a5) : .manuscript(.letter)
            let taken = try PrintedPages(project, design: design, pictures: RandomBook.picture)
            let named = try PrintedPages(project.namingLanguages(), design: design, pictures: RandomBook.picture)
            #expect(taken.texts == named.texts && taken.pages == named.pages, "seed \(seed)")
        }
    }

    /// French parts "ma-gni-fique", English "mag-nifique".
    @Test func aNoteInAFrenchNoteIsHyphenatedInFrench() throws {
        func beginnings(_ language: LanguageTag) throws -> Set<String> {
            var book = Book()
            // Short words between them, so that the long one meets the end of a line in every place. Only it can be parted.
            let long = book.block((0..<400).map { number in Array(repeating: "le", count: number % 7).joined(separator: " ") + " magnifique" }.joined(separator: " "))
            var outer = TextBlock(header: BlockHeader(id: book.ids.make()), inlines: [.footnote(Footnote(id: book.ids.make(), content: [long]))])
            outer.header.language = language
            let text = TextBlock(header: BlockHeader(id: book.ids.make()), inlines: [.text("Here", .none), .footnote(Footnote(id: book.ids.make(), content: [outer]))])
            try book.add("The inn", .chapter, [[text]])
            let pages = try PrintedPages(book.project, design: .book(.a5))
            return Set(pages.pages.flatMap(\.lines).filter(\.endsInHyphen).compactMap { pages.texts[$0.text].words($0.range).split(separator: " ").last.map(String.init) })
        }
        let french = try beginnings("fr"), english = try beginnings("en")
        #expect(!french.isEmpty && french.isSubset(of: ["ma", "magni"]), "\(french)")
        #expect(english == ["mag"])
    }
}
