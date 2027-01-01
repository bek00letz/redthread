import CoreGraphics
import StoryReading

/// Where everything stands on the board of storylines. The book goes down and every storyline is a line beside it. It is worked out
/// from the book and the room there is, and nothing of it is ever kept.
struct StorylinesLayout: Equatable {
    /// How wide words are, in points of the board.
    struct Widths: Equatable {
        var titles: CGFloat, scenes: CGFloat, times: CGFloat
        var names: [CGFloat], new: CGFloat
    }

    struct Block: Equatable {
        let frame: CGRect
        /// As tall as its text is long, where the block had to be taller to be readable.
        let length: CGFloat
    }

    enum Piece: Equatable {
        /// Down from the name to where it begins.
        case stem
        case there
        case away(Int)
        /// To the foot of the book, because nobody said where it comes out.
        case open
    }

    struct Run: Equatable { let piece: Piece, from: CGFloat, to: CGFloat, stops: ClosedRange<Int>? }

    static let line: CGFloat = 20, gap: CGFloat = 4, pad: CGFloat = 12
    /// A page of a novel is as tall as a line on the board, at most.
    private static let most: CGFloat = 0.08
    /// The least a scene takes: with its name, and only with its dots. And what a chapter keeps free above and below them.
    private static let scene: CGFloat = 16, mark: CGFloat = 6, edge: CGFloat = 2

    /// Whether scenes are called by their names.
    private(set) var showsNames = false
    /// With names the board would be so tall that nobody sees the whole book. There the author asks for them.
    private(set) var isLong = false
    private(set) var title = CGRect.zero, words = CGRect.zero, names = CGRect.zero
    private(set) var blocks: [Block] = []
    private(set) var y: [CGFloat] = []
    /// How much of its chapter a stop takes, for the pointer.
    private(set) var slices: [CGRect] = []
    private(set) var x: [CGFloat] = []
    private(set) var tags: [CGRect] = []
    private(set) var new = CGRect.zero
    private(set) var runs: [[Run]] = []
    private(set) var dot: CGFloat = 10
    /// Where the lines end that are open, and where whatever has no place in the book begins.
    private(set) var open: CGFloat?, loose: CGFloat?
    private(set) var step: CGFloat = 0
    /// Points for a word.
    private(set) var scale: CGFloat = 0

    static let nothing = StorylinesLayout()
    private init() {}

    /// - Parameters:
    ///   - room: what can be seen at 100%, without the margins around.
    ///   - wantsNames: what the author chose. Nil for what suits the book.
    init(_ book: StorylinesBook, _ widths: Widths, room: CGSize, wantsNames: Bool? = nil) {
        let placed = book.chapters.indices.filter { !book.chapters[$0].isLoose }
        func least(_ chapter: StorylinesBook.Chapter, _ hasNames: Bool) -> CGFloat {
            guard !chapter.isHeading, chapter.stops.count > 1 else { return Self.line }
            return max(Self.line, CGFloat(chapter.stops.count) * (hasNames ? Self.scene : Self.mark) + Self.edge)
        }
        func total(_ heights: [CGFloat]) -> CGFloat { heights.reduce(0, +) + CGFloat(max(heights.count - 1, 0)) * Self.gap }
        isLong = placed.count > 1 && book.hasScenes && total(placed.map { least(book.chapters[$0], true) }) > 1.5 * max(room.height, 400)

        // Across: the chapters, then as many lines as there are, as far apart as there is room for, and the names like stairs above.
        let count = book.lines.count, hasNumbers = book.chapters.contains { !$0.number.isEmpty }
        let rows = count < 10 ? count + 1 : 8
        func widest(_ step: CGFloat) -> [CGFloat] {
            (widths.names + [widths.new]).enumerated().map { index, width in min(width, 220, index + rows <= count ? CGFloat(rows) * step - 14 : 220) }
        }
        func across(_ step: CGFloat) -> CGFloat { widest(step).enumerated().map { CGFloat($0) * step + $1 }.max() ?? 0 }
        func columns(_ titles: CGFloat, _ hasNames: Bool) -> CGFloat {
            let start = Self.pad + (hasNumbers ? 30 : 4), inner = start + titles + 8 + 48
            title = CGRect(x: start, y: 0, width: titles, height: 0)
            words = CGRect(x: start + titles + 8, y: 0, width: 48, height: 0)
            names = CGRect(x: inner + 20, y: 0, width: hasNames ? min(widths.scenes, 230) + (widths.times > 0 ? min(widths.times, 130) + 16 : 0) : 0, height: 0)
            return (hasNames ? names.maxX : inner) + Self.pad
        }
        let titles = min(max(widths.titles, 60), 190)
        var tries: [(CGFloat, Bool, CGFloat)] = []
        if wantsNames ?? !isLong, book.hasScenes { tries.append((titles, true, wantsNames == true ? 0 : 34)) }
        tries += [(titles, false, 26), (min(titles, 96), false, 0)]
        for (titles, hasNames, enough) in tries {
            let end = columns(titles, hasNames)
            var step: CGFloat = 82
            while step > 26, end + 24 + across(step) > room.width { step -= 2 }
            (self.step, showsNames) = (step, hasNames)
            x = (0...count).map { end + 24 + CGFloat($0) * step }
            if end + 24 + across(step) <= room.width, step >= enough || enough == 0 { break }
        }
        let wide = widest(step), end = x[0] - 24, top = CGFloat(rows) * Self.line + 16
        tags = x.indices.dropLast().map { CGRect(x: x[$0] - 6, y: CGFloat($0 % rows) * Self.line, width: wide[$0] + 12, height: Self.line) }
        new = CGRect(x: x[count] - 6, y: CGFloat(count % rows) * Self.line, width: wide[count] + 12, height: Self.line)

        // Down: everything as tall as it is long, as far as the room goes. What would be too short to read is a line tall.
        let small = book.chapters.map { least($0, showsNames) }
        let isOpen = book.lines.contains { $0.end == nil && $0.stops.contains { !book.stops[$0].isLoose } }
        let free = room.height - top - (isOpen ? 44 : 0) - (placed.count < book.chapters.count ? 40 + total(book.chapters.indices.filter { book.chapters[$0].isLoose }.map { small[$0] }) : 0)
        func tall(_ scale: CGFloat) -> [CGFloat] { placed.map { max(small[$0], scale * CGFloat(book.chapters[$0].words)) } }
        if total(placed.map { small[$0] }) <= free {
            scale = Self.largest(upTo: Self.most) { total(tall($0)) <= free }
        } else {
            // It can't be seen as a whole anyway. Then half of the chapters are as tall as they should be.
            let own = placed.filter { book.chapters[$0].words > 0 }.map { small[$0] / CGFloat(book.chapters[$0].words) }.sorted()
            scale = own.isEmpty ? 0 : min(own[own.count / 2], Self.most)
        }
        (blocks, y, slices) = ([], Array(repeating: 0, count: book.stops.count), Array(repeating: .zero, count: book.stops.count))
        var at = top, smallest = CGFloat.infinity
        for (index, chapter) in book.chapters.enumerated() {
            if chapter.isLoose, loose == nil {
                if isOpen { open = at + 20; at += 44 }
                loose = at + 12
                at += 36
            }
            let length = scale * CGFloat(chapter.words), height = max(small[index], length), frame = CGRect(x: 0, y: at, width: end, height: height)
            blocks.append(Block(frame: frame, length: min(length, height)))
            at += height + Self.gap
            guard !chapter.stops.isEmpty else { continue }
            let parts = chapter.stops.map { CGFloat(book.stops[$0].words) }, floor = chapter.stops.count == 1 ? height : (height - Self.edge) / CGFloat(chapter.stops.count)
            let lowest = chapter.stops.count == 1 ? height : min(showsNames ? Self.scene : Self.mark, floor)
            let share = Self.largest(upTo: height) { share in parts.reduce(0) { $0 + max(lowest, share * $1) } <= height - (parts.count > 1 ? Self.edge : 0) }
            var from = frame.minY + (parts.count > 1 ? Self.edge / 2 : 0)
            for (stop, words) in zip(chapter.stops, parts) {
                let high = parts.count == 1 ? height : max(lowest, share * words)
                slices[stop] = showsNames && !book.stops[stop].title.isEmpty
                    ? CGRect(x: names.minX - 8, y: from, width: names.width + 12, height: min(high, Self.line)) : CGRect(x: 0, y: from, width: end, height: high)
                y[stop] = from + min(high / 2, Self.line / 2)
                smallest = min(smallest, high)
                from += high
            }
        }
        if isOpen, open == nil { open = at + 20 }
        dot = min(10, max(5, smallest - 2))

        // Along the lines.
        let inBook = book.stops.indices.filter { !book.stops[$0].isLoose }
        for (index, line) in book.lines.enumerated() {
            let here = line.stops.filter { !book.stops[$0].isLoose }
            guard let first = here.first, let last = here.last else { runs.append([]); continue }
            var all = [Run(piece: .stem, from: tags[index].maxY, to: y[first], stops: nil)], start = first
            for (one, next) in zip(here, here.dropFirst()) where next - one - 1 >= StoryScene.long(inBook.count) {
                if one > start { all.append(Run(piece: .there, from: y[start], to: y[one], stops: start...one)) }
                all.append(Run(piece: .away(next - one - 1), from: y[one], to: y[next], stops: one...next))
                start = next
            }
            if last > start { all.append(Run(piece: .there, from: y[start], to: y[last], stops: start...last)) }
            if line.end == nil, let open { all.append(Run(piece: .open, from: y[last], to: open, stops: nil)) }
            runs.append(all)
        }
    }

    /// How far to the right anything reaches.
    var right: CGFloat { (tags.map(\.maxX) + [new.maxX]).max() ?? 0 }

    /// Whether a line is drawn at this height, so that whatever crosses it can pass below.
    func isDrawn(_ line: Int, at height: CGFloat) -> Bool { runs[line].last.map { height <= $0.to } ?? false }

    func cell(_ line: Int, _ stop: Int) -> CGPoint { CGPoint(x: x[line], y: y[stop]) }

    private static func largest(upTo most: CGFloat, _ fits: (CGFloat) -> Bool) -> CGFloat {
        if fits(most) { return most }
        var low: CGFloat = 0, high = most
        for _ in 0..<40 {
            let middle = (low + high) / 2
            if fits(middle) { low = middle } else { high = middle }
        }
        return low
    }
}
