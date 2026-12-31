import BookSamples
import CoreText
import CoreGraphics
import Foundation
import ProjectModel
import Testing
@testable import PrintedPages

/// From the text to its page, and from a page back to the text.
@Suite struct PlacesTests {
    @Test func everyLetterFindsItsPageAndEveryPageItsWords() throws {
        for seed in 200..<230 {
            var maker = RandomBook(seed: UInt64(seed))
            let project = try maker.make(.novel), book = try PrintedPages(project, design: seed.isMultiple(of: 2) ? .book(.a5) : .manuscript(.a4), pictures: RandomBook.picture)
            let drawing = PageDrawing(book)
            for (index, page) in book.pages.enumerated() {
                let left = page.isRight ? book.design.margins.inner : book.design.margins.outer
                for line in page.lines {
                    let text = book.texts[line.text]
                    guard let block = text.block, let section = text.section, let own = text.source(of: line.range) else { continue }
                    #expect(book.page(of: BookPlace(section: section, block: block, range: own)) == index, "seed \(seed)")
                    #expect(book.extent(of: block, on: index)?.contains(line.y) == true)
                    // Somewhere in the middle of its letters.
                    let edges = book.edges(line), x = left + (edges.start + edges.end) / 2
                    let word = drawing.word(at: CGPoint(x: x, y: line.y - 2), on: page)
                    #expect(word?.block == block && word?.section == section, "seed \(seed)")
                    if let word { #expect(word.range.lowerBound < own.upperBound && word.range.upperBound > own.lowerBound || own.isEmpty, "seed \(seed): \(word.range) for \(own) in \(text.letters.debugDescription.prefix(90))") }
                }
            }
            for id in project.outline.sections(in: .unplaced) { #expect(book.page(of: BookPlace(section: id)) == nil) }
        }
    }

    @Test func theWordPointedAt() throws {
        var sample = Book()
        let id = try sample.add("Nets", "Nobody mended them, and the harbour kept its own time all winter.")
        let block = try #require(sample.project.sections[id]?.blocks.first), book = try PrintedPages(sample.project, design: .book(.a5)), drawing = PageDrawing(book)
        let page = book.first, line = try #require(page.lines.first { book.texts[$0.text].block == block.id }), text = book.texts[line.text], left = book.design.margins.inner
        let fonts = Fonts(book.design), set = fonts.line(fonts.attributed(text), line)
        for (index, letter) in block.plainText.utf16.enumerated() where line.range.contains(index) {
            let from = CTLineGetOffsetForStringIndex(set, index, nil), to = CTLineGetOffsetForStringIndex(set, index + 1, nil)
            for part in [0.1, 0.9] {
                let place = try #require(drawing.word(at: CGPoint(x: left + line.x + from + (to - from) * part, y: line.y - 3), on: page))
                let word = (block.plainText as NSString).substring(with: NSRange(place.range))
                #expect(!word.contains(" "))
                // A space, a comma or a full stop belongs to the word before it.
                if ![0x20, 0x2C, 0x2E].contains(letter) { #expect(place.range.contains(index), "\(word) at \(index)") } else { #expect(place.range.upperBound <= index) }
            }
        }
        let title = try #require(page.lines.first { book.texts[$0.text].section != nil && book.texts[$0.text].block == nil })
        #expect(drawing.word(at: CGPoint(x: left + 100, y: title.y), on: page) == BookPlace(section: id))
    }

    @Test func aPageIsReadInWholeParagraphs() throws {
        var sample = Book()
        let words = Array(repeating: "Extraordinarily complicated circumstances notwithstanding, somebody remembered.", count: 6).joined(separator: " ")
        try sample.add("Nets", words, "And then.")
        let book = try PrintedPages(sample.project, design: .book(.digest))
        #expect(book.first.lines.contains { $0.endsInHyphen }, "Something is broken for this to matter")
        #expect(book.readAloud(book.first).hasSuffix("\n\(words)\nAnd then."))
    }

    /// Whoever keeps pages asks this whether they are still right.
    @Test func whatDecidesAboutPages() throws {
        var sample = Book()
        let id = try sample.add("Nets", "Nobody mended them.")
        let before = sample.project, source = BookSource(before)
        var other = before
        other.wordTarget = 1000
        PageChoice(.book, .a5).save(in: &other)
        #expect(BookSource(other) == source)
        other.title = "Nets and ropes"
        #expect(BookSource(other) != source)
        other = before
        try other.setSection(ProjectSection(header: before.sections[id]!.header, scenes: []))
        #expect(BookSource(other) != source)
    }
}
