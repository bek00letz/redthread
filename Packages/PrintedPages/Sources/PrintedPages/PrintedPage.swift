import Foundation
import ProjectModel

/// One line on a page: which letters, and where they stand. It takes little room, because a long book has twenty thousand.
public struct SetLine: Hashable, Sendable {
    /// Which of `PrintedPages.texts`.
    public var text: Int
    public var range: Range<Int>
    /// From the left edge of the text to the first letter, and from the top of the page down to the line it stands on.
    public var x = 0.0, y = 0.0
    /// What every space in it is wider by.
    public var stretch = 0.0
    public var endsInHyphen = false
}

public struct PrintedPage: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        /// Only a few words, a third of the way down: the title page, a dedication, a motto, the name of a part.
        case display
        /// Where a chapter begins.
        case opening
        case running
        /// One picture and what it says below, and nothing else.
        case picture
        /// Nothing, so that what follows is on the right of an open book.
        case blank
    }

    public var kind: Kind
    public var section: SectionID?
    /// The number printed on it. Nil where none is.
    public var number: Int?
    /// On the right of an open book.
    public var isRight: Bool
    public var lines: [SetLine] = []
    public var pictures: [SetPicture] = []
    /// The first of `lines` that is in a footnote.
    public var notesStart: Int?
    /// How far down the short line above the footnotes is.
    public var noteRule: Double?
}

/// Puts lines on pages. Nothing here knows about letters.
struct Paginator {
    struct Row {
        var line: SetLine?
        var height: Double
        /// A page may end above it.
        var mayStartPage = true
        /// Only room, which nobody needs at the top of a page.
        var isSpace = false
        /// An empty line between two scenes, which this sign stands for where a page ends or begins.
        var signAtEdge: SetLine?
        /// Footnotes whose numbers are in it.
        var notes: [Int] = []
        /// In the middle of its height.
        var picture: SetPicture?
        /// A page of its own, which comes after the one this row would be on. The text goes on without a gap.
        var plate: Plate?

        fileprivate var isVisible: Bool { !isSpace && plate == nil }
    }

    /// A picture that has a page to itself, with its caption.
    struct Plate { var picture: SetPicture, lines: [SetLine] = [] }

    struct Page { var lines: [SetLine] = [], notes: [SetLine] = [], pictures: [SetPicture] = [], rule: Double?, isPlate = false }

    /// Of the text, without margins.
    var height: Double
    /// From one line to the next, in the text and in footnotes, and the room between the two.
    var leading: Double, noteLeading: Double, noteGap: Double
    /// No footnote begins with fewer lines than this at the end of a page, unless it has fewer.
    private static let fewestLines = 2
    /// Where a line stands in its row.
    static let foot = 0.2

    /// - Parameter notes: the lines of each footnote.
    func pages(_ rows: [Row], notes: [[SetLine]]) -> [Page] {
        var pages: [Page] = [], start = 0, waiting: [SetLine] = []
        while true {
            while start < rows.count, rows[start].isSpace { start += 1 }
            if start == rows.count, waiting.isEmpty { return pages }
            var end = end(of: rows, from: start, notes, waiting: waiting.count)
            // One that stands exactly between two pages comes right after the first.
            while end < rows.count, rows[end].plate != nil, rows[end].notes.isEmpty { end += 1 }
            let page = page(rows, start..<end, notes, &waiting)
            if !page.lines.isEmpty || !page.notes.isEmpty || !page.pictures.isEmpty { pages.append(page) }
            pages += rows[start..<end].compactMap(\.plate).map { Page(lines: $0.lines, pictures: [$0.picture], isPlate: true) }
            start = end
        }
    }

    private func room(_ lines: Int) -> Double { lines == 0 ? 0 : noteGap + Double(lines) * noteLeading }

    /// How many lines of a footnote from the page before a page takes, so that some of the text is on it as well.
    private func taken(_ waiting: Int, besideRows: Bool) -> Int {
        let free = height - noteGap - (besideRows ? min(height / 3, 4 * leading) : 0)
        return min(waiting, max(1, Int((free + 0.01) / noteLeading)))
    }

    /// Where the page that begins with a row ends.
    private func end(of rows: [Row], from start: Int, _ notes: [[SetLine]], waiting: Int) -> Int {
        if start == rows.count { return start }
        var end = start, used = 0.0, lines = taken(waiting, besideRows: true)
        let isFull = lines < waiting
        while end < rows.count {
            let row = rows[end]
            // All footnotes of a page are complete, but for the last one.
            var least = lines, all = lines
            for note in row.notes { (least, all) = (all + min(Self.fewestLines, notes[note].count), all + notes[note].count) }
            if used + row.height + room(least) > height + 0.01 || isFull && !row.notes.isEmpty { break }
            used += row.height
            end += 1
            // The rest goes on over the page, and nothing more fits on this one.
            if used + room(all) > height + 0.01 { break }
            lines = all
        }
        if end == rows.count { return end }
        // At least one, or it would go on for ever.
        if end == start { return start + 1 }
        var stop = end
        while stop > start, !rows[stop].mayStartPage { stop -= 1 }
        return stop > start ? stop : end
    }

    private func page(_ rows: [Row], _ range: Range<Int>, _ notes: [[SetLine]], _ waiting: inout [SetLine]) -> Page {
        var page = Page(), y = 0.0
        let first = range.first { rows[$0].isVisible }, last = range.last { rows[$0].isVisible }
        for index in range {
            let row = rows[index], isAtEdge = index == first || index == last
            y += row.height
            if var picture = row.picture {
                picture.y = y - (row.height + picture.height) / 2
                picture.linesBefore = page.lines.count
                page.pictures.append(picture)
            }
            if var line = (isAtEdge ? row.signAtEdge : nil) ?? row.line {
                line.y = y - Self.foot * leading
                page.lines.append(line)
            }
        }
        let fresh = rows[range].flatMap(\.notes).flatMap { notes[$0] }, all = waiting + fresh
        let count = fresh.isEmpty ? taken(waiting.count, besideRows: !range.isEmpty) : min(all.count, max(1, Int((height - noteGap - y + 0.01) / noteLeading)))
        waiting = Array(all.dropFirst(count))
        guard count > 0, !all.isEmpty else { return page }
        let top = height - Double(count) * noteLeading
        page.rule = top - noteGap * 0.4
        page.notes = all.prefix(count).enumerated().map { index, line in
            var line = line
            line.y = top + (Double(index + 1) - Self.foot) * noteLeading
            return line
        }
        return page
    }
}
