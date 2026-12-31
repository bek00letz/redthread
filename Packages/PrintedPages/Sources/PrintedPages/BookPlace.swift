import CoreText
import Foundation
import ProjectModel

// The way from a page to the author's text and back.

/// Somewhere in the author's text, wherever a design puts it.
public struct BookPlace: Hashable, Sendable {
    public var section: SectionID
    /// Nil for the title.
    public var block: BlockID?
    /// Letters of that paragraph, in UTF-16 units. Empty for a title.
    public var range: Range<Int>

    public init(section: SectionID, block: BlockID? = nil, range: Range<Int> = 0..<0) {
        (self.section, self.block, self.range) = (section, block, range)
    }
}

/// Everything of a project that decides what its pages show. If two are the same, so are the pages of one design.
public struct BookSource: Hashable, Sendable {
    private let title: ExactString, author: ExactString, language: LanguageTag, form: FormID
    private let outline: Outline, sections: [SectionID: ProjectSection]

    public init(_ project: Project) {
        (title, author, language, form) = (project.title, project.author, project.language, project.form)
        (outline, sections) = (project.outline, project.sections)
    }
}

extension SetText {
    /// Where these letters stand in the author's paragraph. Nil if the app added all of them.
    func source(of range: Range<Int>) -> Range<Int>? {
        var found: Range<Int>?
        for run in runs {
            guard let source = run.source else { continue }
            let own = run.range.clamped(to: range)
            if own.isEmpty { continue }
            let start = source + own.lowerBound - run.range.lowerBound, end = start + own.count
            found = found.map { min($0.lowerBound, start)..<max($0.upperBound, end) } ?? start..<end
        }
        return found
    }
}

extension PrintedPages {
    /// Which of `pages` these words are on. Nil if they are on none: the chapter has no place in the book, or nothing is
    /// written in that paragraph.
    public func page(of place: BookPlace) -> Int? {
        guard let start = chapters.first(where: { $0.section == place.section })?.page else { return nil }
        guard let block = place.block else { return start }
        var best: Int?
        for index in start..<pages.count {
            let page = pages[index]
            if let other = page.section, other != place.section { break }
            for line in page.lines where texts[line.text].block == block {
                guard let own = texts[line.text].source(of: line.range) else { continue }
                if own.lowerBound > place.range.lowerBound { return best ?? index }
                best = index
                if place.range.lowerBound < own.upperBound { return index }
            }
        }
        return best
    }

    /// The first words of the author on a page. Nil where there are none.
    public func place(on index: Int) -> BookPlace? {
        guard pages.indices.contains(index), let section = pages[index].section else { return nil }
        for line in pages[index].lines {
            guard texts[line.text].section == section else { continue }
            if let block = texts[line.text].block {
                if let own = texts[line.text].source(of: line.range) { return BookPlace(section: section, block: block, range: own) }
            } else { return BookPlace(section: section) }
        }
        return nil
    }

    /// How far down a page a paragraph begins and ends, for a mark beside it.
    public func extent(of block: BlockID, on index: Int) -> ClosedRange<Double>? {
        guard pages.indices.contains(index) else { return nil }
        let rows = pages[index].lines.filter { texts[$0.text].block == block }.map(\.y)
        guard let first = rows.min(), let last = rows.max() else { return nil }
        return first - design.textSize * 0.75...last + design.textSize * 0.25
    }

    /// Everything on a page as somebody would read it out: whole paragraphs, no broken words, and what the pictures show.
    public func readAloud(_ page: PrintedPage) -> String {
        var parts: [String] = [], open: (text: Int, range: Range<Int>)?, pictures = page.pictures[...]
        func close() {
            if let open { parts.append(texts[open.text].words(open.range).trimmingCharacters(in: .whitespacesAndNewlines)) }
            open = nil
        }
        func show(_ picture: SetPicture) { parts.append(picture.words.isEmpty ? "Picture" : "Picture: \(picture.words)") }
        for (index, line) in page.lines.enumerated() {
            while let next = pictures.first, next.linesBefore <= index {
                close()
                show(next)
                pictures.removeFirst()
            }
            if line.range.isEmpty { continue }
            if let last = open, last.text == line.text {
                open = (line.text, last.range.lowerBound..<max(last.range.upperBound, line.range.upperBound))
            } else {
                close()
                open = (line.text, line.range)
            }
        }
        close()
        pictures.forEach(show)
        return parts.filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

extension PageDrawing {
    /// The word somebody points at, or the nearest one.
    /// - Parameter point: from the upper left corner of the page.
    /// - Returns: nil on a page without anything of the author's, such as the title page the app makes.
    public func word(at point: CGPoint, on page: PrintedPage) -> BookPlace? {
        guard let section = page.section else { return nil }
        let middle = book.design.textSize * 0.3
        let near = page.lines.filter { !$0.range.isEmpty && book.texts[$0.text].section != nil }
            .min { abs($0.y - middle - point.y) < abs($1.y - middle - point.y) }
        guard let near, let block = book.texts[near.text].block else { return BookPlace(section: section) }
        let text = book.texts[near.text], left = page.isRight ? book.design.margins.inner : book.design.margins.outer
        let letter = near.range.lowerBound + letter(at: point.x - left - near.x, in: near)
        var word = letter..<letter + 1
        let letters = text.letters as NSString
        // The word itself, or the last one before a space or a full stop, if that is on this line.
        letters.enumerateSubstrings(in: NSRange(location: 0, length: letters.length), options: [.byWords, .substringNotRequired]) { _, range, _, stop in
            if range.location <= letter, range.location + range.length > near.range.lowerBound { word = range.location..<range.location + range.length }
            if range.location + range.length > letter { stop.pointee = true }
        }
        guard let own = text.source(of: word) ?? text.source(of: near.range) else { return BookPlace(section: section) }
        return BookPlace(section: section, block: block, range: own)
    }

    /// Which letter of a line is this far from where the line begins.
    private func letter(at x: Double, in line: SetLine) -> Int {
        let set = fonts.line(attributed(line.text), line), index = max(0, CTLineGetStringIndexForPosition(set, CGPoint(x: x, y: 0)))
        guard index > 0 else { return 0 }
        // Core Text names the nearest gap between two letters. The letter pointed at can be on either side of it.
        let before = CTLineGetOffsetForStringIndex(set, index - 1, nil), at = CTLineGetOffsetForStringIndex(set, index, nil)
        let isBefore = (min(before, at)...max(before, at)).contains(x) || index >= line.range.count
        return min(isBefore ? index - 1 : index, line.range.count - 1)
    }
}
