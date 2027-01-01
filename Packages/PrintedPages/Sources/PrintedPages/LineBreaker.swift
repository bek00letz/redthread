import CoreText
import Foundation
import ProjectModel

/// Breaks a paragraph into lines, looking at all of it at once. No line is loose only because the one before it was full,
/// and the last one is not a single short word if that costs nothing anybody would see.
///
/// The same text, design and font always give the same lines.
struct LineBreaker {
    struct Measure {
        /// From edge to edge, and what the first and the other lines are set in by.
        var width: Double, first: Double, others: Double
        var isJustified: Bool, hyphenates: Bool
    }

    /// What is worse than what. Lines cost what they look like, and these are weighed against that.
    ///
    /// For even edges, a line whose spaces are half as wide again costs about 100, and one with spaces twice as wide 6,400.
    /// For ragged ones, a line that leaves a quarter of its width empty costs about 60.
    private enum Cost {
        static let hyphen = 60.0, secondHyphen = 900.0, hyphenInName = 300.0, hyphenBeforeEnd = 1000.0
        static let lonelyWord = 1000.0, lonelyWordRagged = 80.0
        /// Inside a word that is wider than the page.
        static let torn = 1e6
    }

    private struct Place {
        /// Where the line ends, without its spaces, and where the next one starts.
        var end: Int, next: Int
        var cost = 0.0
        var isHyphen = false
    }

    let fonts: Fonts

    /// Lines without their height on the page. Every letter is in exactly one of them, except the spaces between two.
    /// - Parameters:
    ///   - number: which of the texts it is.
    ///   - part: only these letters, where a page ended in the paragraph. Nil for all of them.
    func lines(_ text: SetText, _ attributed: NSAttributedString, number: Int, _ measure: Measure, _ part: Range<Int>? = nil) -> [SetLine] {
        guard text.length > 0 else { return [SetLine(text: number, range: 0..<0)] }
        let letters = attributed.string as NSString, widths = widths(attributed)
        var result: [SetLine] = [], start = part?.lowerBound ?? 0
        let limit = part?.upperBound ?? letters.length
        // A line break the author made is one.
        while true {
            let rest = NSRange(location: start, length: limit - start)
            let stop = letters.range(of: "\u{2028}", range: rest).location, end = stop == NSNotFound ? limit : stop
            let first = start == 0 ? measure.first : 0
            result += lines(text, attributed, letters, widths, start..<end, number, measure, first: first)
            if stop == NSNotFound { return result }
            start = end + 1
        }
    }

    private func lines(
        _ text: SetText, _ attributed: NSAttributedString, _ letters: NSString, _ widths: Widths, _ range: Range<Int>, _ number: Int,
        _ measure: Measure, first: Double
    ) -> [SetLine] {
        if range.isEmpty { return [SetLine(text: number, range: range)] }
        let places = places(text, letters, widths, range, measure, first: first)
        let path = best(places, widths, measure, first: first)
        return zip(path, path.dropFirst()).map { from, to in
            var line = SetLine(text: number, range: places[from].next..<max(places[from].next, places[to].end), endsInHyphen: places[to].isHyphen)
            let inset = from == 0 ? first : measure.others, room = measure.width - inset
            line.x = inset
            let isLast = to == places.count - 1
            if measure.isJustified {
                let gaps = (line.range.dropLast().count { Fonts.givesWay(letters.character(at: $0)) })
                let slack = room - Fonts.width(fonts.line(attributed, line))
                if gaps > 0, !isLast || slack < 0 { line.stretch = slack / Double(gaps) }
            }
            return line
        }
    }

    // MARK: How wide

    private struct Widths {
        /// Up to each letter, and how many spaces or signs before it give way.
        var sums: [Double], gaps: [Int]
        var hyphen: Double, space: Double
    }

    private func widths(_ text: NSAttributedString) -> Widths {
        let count = text.length, letters = text.string as NSString
        var own = [Double](repeating: 0, count: count)
        for run in CTLineGetGlyphRuns(CTLineCreateWithAttributedString(text)) as! [CTRun] {
            let glyphs = CTRunGetGlyphCount(run)
            var advances = [CGSize](repeating: .zero, count: glyphs), places = [CFIndex](repeating: 0, count: glyphs)
            CTRunGetAdvances(run, CFRange(), &advances)
            CTRunGetStringIndices(run, CFRange(), &places)
            for glyph in 0..<glyphs where own.indices.contains(places[glyph]) { own[places[glyph]] += advances[glyph].width }
        }
        var sums = [0.0], gaps = [0]
        sums.reserveCapacity(count + 1)
        gaps.reserveCapacity(count + 1)
        for index in 0..<count {
            sums.append(sums[index] + own[index])
            gaps.append(gaps[index] + (Fonts.givesWay(letters.character(at: index)) ? 1 : 0))
        }
        let font = text.attribute(.init(kCTFontAttributeName as String), at: 0, effectiveRange: nil) as! CTFont
        func width(_ sign: String) -> Double {
            Fonts.width(CTLineCreateWithAttributedString(NSAttributedString(string: sign, attributes: [.init(kCTFontAttributeName as String): font])))
        }
        return Widths(sums: sums, gaps: gaps, hyphen: width("-"), space: width("n n") - width("nn"))
    }

    // MARK: Where a line may end

    private func places(_ text: SetText, _ letters: NSString, _ widths: Widths, _ range: Range<Int>, _ measure: Measure, first: Double) -> [Place] {
        var result = [Place(end: range.lowerBound, next: range.lowerBound)]
        let narrowest = measure.width - max(first, measure.others)
        let locale = Locale(identifier: text.language.name.string) as CFLocale
        let tokenizer = CFStringTokenizerCreate(nil, letters, CFRange(location: range.lowerBound, length: range.count), kCFStringTokenizerUnitLineBreak, locale)
        var start = range.lowerBound
        func piece(to next: Int) {
            var end = next
            while end > start, Self.isSpace(letters.character(at: end - 1)) { end -= 1 }
            if widths.sums[end] - widths.sums[start] > narrowest {
                // An address, or a word longer than the line. It has to end somewhere.
                var index = start
                while index < end {
                    let letter = letters.rangeOfComposedCharacterSequence(at: index)
                    if index > start { result.append(Place(end: index, next: index, cost: Cost.torn)) }
                    index = letter.location + letter.length
                }
            } else if measure.hyphenates {
                result += hyphens(text, letters, start..<end)
            }
            let isSoft = end == next && end > start && letters.character(at: end - 1) == 0xAD
            result.append(Place(end: end, next: next, cost: isSoft ? Cost.hyphen : 0, isHyphen: isSoft))
            start = next
        }
        while CFStringTokenizerAdvanceToNextToken(tokenizer) != [] {
            let token = CFStringTokenizerGetCurrentTokenRange(tokenizer), next = token.location + token.length
            // A line never begins with a dash that belongs to the words before it.
            if next < range.upperBound, [0x2013, 0x2014].contains(letters.character(at: next)), !Self.isSpace(letters.character(at: next - 1)) { continue }
            if next > start { piece(to: next) }
        }
        if start < range.upperBound { piece(to: range.upperBound) }
        result[result.count - 1].cost = 0
        result[result.count - 1].isHyphen = false
        return result
    }

    private static func isSpace(_ unit: UInt16) -> Bool {
        switch unit {
        case 0x20, 0x1680, 0x2000...0x2006, 0x2008...0x200B, 0x205F, 0x3000: true
        default: false
        }
    }

    private func hyphens(_ text: SetText, _ letters: NSString, _ range: Range<Int>) -> [Place] {
        var result: [Place] = [], start: Int?
        func word(_ word: Range<Int>) {
            guard word.count >= 6, let language = text.runs.first(where: { $0.range.contains(word.lowerBound) })?.look.language else { return }
            let locale = Locale(identifier: language.name.string)
            guard CFStringIsHyphenationAvailableForLocale(locale as CFLocale) else { return }
            // Names stay whole if they can. In German every noun has a capital.
            let isCapital = CharacterSet.uppercaseLetters.contains(Unicode.Scalar(letters.character(at: word.lowerBound)) ?? "a")
            let isName = isCapital && !["de", "lb"].contains(locale.language.languageCode?.identifier)
            var found: [Place] = [], limit = word.upperBound
            while true {
                let place = CFStringGetHyphenationLocationBeforeIndex(letters, limit, CFRange(location: word.lowerBound, length: word.count), 0, locale as CFLocale, nil)
                if place == kCFNotFound || place < word.lowerBound + 2 || place >= limit { break }
                if word.upperBound - place >= 3 { found.append(Place(end: place, next: place, cost: Cost.hyphen + (isName ? Cost.hyphenInName : 0), isHyphen: true)) }
                limit = place
            }
            result += found.reversed()
        }
        for index in range {
            let isLetter = Unicode.Scalar(letters.character(at: index))?.properties.isAlphabetic ?? false
            if isLetter { start = start ?? index } else if let first = start { word(first..<index); start = nil }
        }
        if let first = start { word(first..<range.upperBound) }
        return result
    }

    // MARK: The best way through

    private func best(_ places: [Place], _ widths: Widths, _ measure: Measure, first: Double) -> [Int] {
        var costs = [Double](repeating: .infinity, count: places.count), from = [Int](repeating: 0, count: places.count)
        costs[0] = 0
        let last = places.count - 1
        for to in 1...last {
            let end = places[to]
            for start in stride(from: to - 1, through: 0, by: -1) {
                let begin = places[start].next, room = measure.width - (start == 0 ? first : measure.others)
                let natural = widths.sums[max(end.end, begin)] - widths.sums[begin] + (end.isHyphen ? widths.hyphen : 0), slack = room - natural
                // What is before it can only make the line longer.
                if slack < -room * 0.12, start < to - 1 { break }
                guard costs[start] < .infinity else { continue }
                var cost: Double
                // A gap at the end of a line gives nothing.
                let inside = max(0, widths.gaps[max(end.end - 1, begin)] - widths.gaps[begin])
                if to == last, slack >= 0 {
                    let isLonely = start > 0 && start == to - 1 && natural < room / 6
                    cost = isLonely ? (measure.isJustified ? Cost.lonelyWord : Cost.lonelyWordRagged) : 0
                    if places[start].isHyphen { cost += Cost.hyphenBeforeEnd }
                } else if measure.isJustified {
                    // Space can shrink by a fifth, and grow by half before anybody sees it.
                    let give = Double(inside) * widths.space * (slack < 0 ? 0.2 : 0.5), ratio = give > 0 ? abs(slack) / give : .infinity
                    if slack < -0.01, ratio > 1 { cost = start == to - 1 ? 1e9 : .infinity } else {
                        let badness = min(100 * ratio * ratio * ratio, 1e5)
                        cost = (1 + badness) * (1 + badness) / 100
                    }
                } else {
                    let empty = slack / room * 10
                    cost = slack < -0.01 ? (start == to - 1 ? 1e9 : .infinity) : empty * empty * 10
                }
                cost += end.cost
                if end.isHyphen, places[start].isHyphen { cost += Cost.secondHyphen }
                if costs[start] + cost < costs[to] { (costs[to], from[to]) = (costs[start] + cost, start) }
            }
        }
        var path = [last]
        while let place = path.last, place > 0 { path.append(from[place]) }
        return path.reversed()
    }
}
