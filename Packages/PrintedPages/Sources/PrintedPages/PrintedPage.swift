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
        /// Which speech it belongs to, and which paragraph of those that can be set anew.
        var speech: Int?, paragraph: Int?
        /// A page of its own, which comes after the one this row would be on. The text goes on without a gap.
        var plate: Plate?

        fileprivate var isVisible: Bool { !isSpace && plate == nil }
    }

    /// A name and what is said below it.
    struct Speech {
        /// What stands below where a page ends in the middle of it, and above where the next one goes on.
        var more: [Row] = [], again: [Row] = []
    }

    /// One that a page may end in, but only after a sentence. Both halves are broken into lines anew.
    struct Paragraph {
        /// Where a sentence ends, without its spaces, and where the next one begins.
        var sentences: () -> [(end: Int, next: Int)]
        var rows: (Range<Int>) -> [Row]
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
    func pages(_ rows: [Row], notes: [[SetLine]], speeches: [Speech] = [], paragraphs: [Paragraph] = []) -> [Page] {
        var rows = rows, pages: [Page] = [], start = 0, waiting: [SetLine] = []
        while true {
            while start < rows.count, rows[start].isSpace { start += 1 }
            if start == rows.count, waiting.isEmpty { return pages }
            var end = end(of: &rows, from: start, notes, waiting: waiting.count, speeches, paragraphs)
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
    private func end(
        of rows: inout [Row], from start: Int, _ notes: [[SetLine]], waiting: Int, _ speeches: [Speech], _ paragraphs: [Paragraph]
    ) -> Int {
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
        if let speech = rows[end].speech, end > start, rows[end - 1].speech == speech,
           let stop = part(speeches[speech], paragraphs, &rows, from: start, over: end, height - room(lines)) { return stop }
        var stop = end
        while stop > start, !rows[stop].mayStartPage { stop -= 1 }
        return stop > start ? stop : end
    }

    /// Ends a page in the middle of a speech, as far down as it goes.
    /// - Parameters:
    ///   - over: the first row that has no room any more.
    ///   - room: for everything on the page but footnotes.
    /// - Returns: where the page ends. Nil if all of the speech can wait for the next one.
    private func part(_ speech: Speech, _ paragraphs: [Paragraph], _ rows: inout [Row], from start: Int, over: Int, _ room: Double) -> Int? {
        let id = rows[over].speech
        var first = over
        while first > start, rows[first - 1].speech == id { first -= 1 }
        let last = rows[over...].prefix { $0.speech == id }.endIndex, room = room - speech.more.reduce(0) { $0 + $1.height } + 0.01
        func used(to end: Int) -> Double { rows[start..<end].reduce(0) { $0 + $1.height } }
        /// - Parameter fewest: lines of what is said, on either side.
        func cut(fewest: Int) -> (range: Range<Int>, above: [Row], below: [Row])? {
            var end = over
            while end > first {
                // The paragraph around the last line that has room, and as much of it as goes on.
                guard let own = rows[end - 1].paragraph else { end -= 1; continue }
                var top = end - 1, foot = end
                while top > first, rows[top - 1].paragraph == own { top -= 1 }
                while foot < last, rows[foot].paragraph == own { foot += 1 }
                let isFirst = !rows[first..<top].contains { $0.paragraph != nil }
                // All of it, if something else follows in this speech.
                if foot <= over, foot < last, used(to: foot) <= room, foot - top >= fewest || !isFirst { return (foot..<foot, [], []) }
                if let from = rows[top].line?.range.lowerBound, let to = rows[foot - 1].line?.range.upperBound {
                    let paragraph = paragraphs[own], free = room - used(to: top)
                    for sentence in paragraph.sentences().reversed() where sentence.end > from && sentence.next < to {
                        let above = paragraph.rows(from..<sentence.end)
                        if above.count < (isFirst ? fewest : 1) || above.reduce(0, { $0 + $1.height }) > free { continue }
                        let below = paragraph.rows(sentence.next..<to)
                        if below.count >= fewest || foot < last { return (top..<foot, above, below) }
                    }
                }
                end = top
            }
            return nil
        }
        func turn(_ range: Range<Int>, _ above: [Row], _ below: [Row]) -> Int {
            rows.replaceSubrange(range, with: above + speech.more + speech.again + below)
            return range.lowerBound + above.count + speech.more.count
        }
        if let (range, above, below) = cut(fewest: 2) { return turn(range, above, below) }
        // It can wait, unless the page has nothing else.
        if first > start, rows[start + 1...first].contains(where: \.mayStartPage) { return nil }
        if let (range, above, below) = cut(fewest: 1) { return turn(range, above, below) }
        // One sentence that is longer than a page ends anywhere.
        var end = over
        while end > first + 1, used(to: end) > room || rows[end - 1].paragraph == nil { end -= 1 }
        return end > first + 1 ? turn(end..<end, [], []) : nil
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
