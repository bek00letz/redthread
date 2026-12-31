import CoreGraphics
import CoreText
import Foundation
import ProjectModel

/// Draws pages, for paper, a PDF or the screen. Use one for many pages: it keeps the fonts.
public final class PageDrawing {
    private let book: PrintedPages, fonts: Fonts
    private var last: (text: Int, attributed: NSAttributedString)?

    public init(_ book: PrintedPages) {
        self.book = book
        fonts = Fonts(book.design)
    }

    /// - Parameter context: with its origin at the lower left corner of the page, as in a PDF.
    public func draw(_ page: PrintedPage, in context: CGContext) {
        let design = book.design, left = page.isRight ? design.margins.inner : design.margins.outer
        context.saveGState()
        defer { context.restoreGState() }
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.textMatrix = .identity
        // Whoever copies the text of a PDF or has it read aloud gets it in the order it is drawn.
        drawFurniture(page, left, in: context)
        for line in page.lines where !line.range.isEmpty { put(fonts.line(attributed(line.text), line), left + line.x, line.y, in: context) }
        if let rule = page.noteRule {
            context.fill(CGRect(x: left, y: design.size.height - rule, width: design.textWidth * 0.15, height: 0.4))
        }
    }

    private func attributed(_ text: Int) -> NSAttributedString {
        if let last, last.text == text { return last.attributed }
        let made = fonts.attributed(book.texts[text])
        last = (text, made)
        return made
    }

    /// - Parameter y: from the top of the page.
    private func put(_ line: CTLine, _ x: Double, _ y: Double, in context: CGContext) {
        let y = book.design.size.height - y
        context.textPosition = CGPoint(x: x, y: y)
        CTLineDraw(line, context)
        // Core Text draws no line through words by itself.
        var place = x
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let width = CTRunGetTypographicBounds(run, CFRange(), nil, nil, nil), attributes = CTRunGetAttributes(run) as! [NSAttributedString.Key: Any]
            if attributes[Fonts.struck] != nil, let font = attributes[.init(kCTFontAttributeName as String)] {
                let height = CTFontGetXHeight(font as! CTFont) / 2
                context.fill(CGRect(x: place, y: y + height, width: width, height: 0.6))
            }
            place += width
        }
    }

    // MARK: What every page has

    private func line(_ words: String, scale: Double = 1, smallCapitals: Bool = false) -> CTLine {
        var text = SetText(), look = SetText.Look(size: book.design.textSize * scale, language: book.language)
        look.isSmallCapitals = smallCapitals
        if smallCapitals { look.tracking = look.size * 0.09 }
        text.isRightToLeft = Direction.startsRightToLeft(words.unicodeScalars)
        text.add(words, look, from: nil)
        return CTLineCreateWithAttributedString(fonts.attributed(text))
    }

    /// A long title ends in an ellipsis.
    private func cut(_ words: String, to room: Double, _ line: (String) -> CTLine) -> CTLine {
        let whole = line(words)
        if Fonts.width(whole) <= room { return whole }
        var kept = words
        while !kept.isEmpty {
            kept.removeLast()
            let shorter = line(kept.trimmingCharacters(in: .whitespaces) + "…")
            if Fonts.width(shorter) <= room { return shorter }
        }
        return line("…")
    }

    private func drawFurniture(_ page: PrintedPage, _ left: Double, in context: CGContext) {
        guard let number = page.number else { return }
        let design = book.design, right = left + design.textWidth, middle = left + design.textWidth / 2, locale = Locale(identifier: book.language.name.string)
        switch design.furniture {
        case .manuscript:
            let head = design.margins.top - design.leading * 1.2, names = [book.author, book.title.uppercased(with: locale)].filter { !$0.isEmpty }
            // All of it is one line, so that it is read as one. The number is never cut off, however long the title is.
            let whole = cut(names.joined(separator: " / "), to: design.textWidth) { line($0 + (names.isEmpty ? "" : " / ") + "\(number)") }
            put(whole, right - Fonts.width(whole), head, in: context)
        case .book:
            let folio = line("\(number)", scale: 0.95), width = Fonts.width(folio)
            if page.kind == .opening {
                return put(folio, middle - width / 2, design.size.height - design.margins.bottom + design.leading * 2, in: context)
            }
            let head = design.margins.top - design.leading * 1.5
            put(folio, page.isRight ? right - width : left, head, in: context)
            let chapter = page.isRight ? book.chapters.last { $0.section == page.section }?.name ?? "" : ""
            let words = chapter.isEmpty ? book.title : chapter
            if words.isEmpty { return }
            let title = cut(words.lowercased(with: locale), to: design.textWidth * 0.75) { line($0, scale: 0.9, smallCapitals: true) }
            put(title, middle - Fonts.width(title) / 2, head, in: context)
        }
    }
}
