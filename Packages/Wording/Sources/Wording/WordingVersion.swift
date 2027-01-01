import Foundation
import ProjectModel
import ProjectSession

/// Other words for those the author selected. It changes nothing before the author takes it.
public struct WordingVersion: Hashable, Sendable {
    /// As the author would read it, with their holes and lines.
    public let text: String
    /// Only the words that are new, so everything else keeps its look.
    private let changes: [Project.NameChange]
    private let words: SelectedWords

    /// Nil if it can't stand in the text without touching something that has to stay.
    /// - Parameter text: with the signs in it, as `WordingRules` let it through.
    init?(_ text: String, of words: SelectedWords) {
        let pieces = text.split(separator: SelectedWords.paragraph, omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard pieces.count == words.parts.count else { return nil }
        var changes: [Project.NameChange] = [], shown: [String] = []
        for (piece, part) in zip(pieces, words.parts) {
            let old = Token.read(part.text, part.kept), new = Token.read(piece, part.kept)
            guard let parts = Token.changes(from: old, to: new, at: part.range.lowerBound) else { return nil }
            if !parts.isEmpty { changes.append(.init(.block(part.block), was: part.was, parts: parts)) }
            shown.append(new.map(\.real).joined())
        }
        if changes.isEmpty { return nil }
        (self.text, self.changes, self.words) = (shown.joined(separator: "\n"), changes, words)
    }

    /// Puts it in the place of the words. Throws and changes nothing if they read otherwise by now.
    /// - Returns: where the new words end.
    @discardableResult
    func take(in project: inout Project) throws -> Int {
        var copy = project
        try copy.rename(changes)
        var end = 0
        for part in words.parts {
            guard let block = copy.sections[words.section]?.block(part.block), let old = project.sections[words.section]?.block(part.block),
                  let start = copy.sections[words.section]?.position(of: part.block) else { throw EditError.textChanged }
            let change = changes.first { $0.place == .block(part.block) }
            let range = part.range.lowerBound..<(part.range.upperBound + block.length - old.length)
            for (place, marks) in Self.looks(from: old, part.range, to: block, range, change?.parts ?? []) {
                try copy.mark((start + place.lowerBound)..<(start + place.upperBound), in: words.section) { $0 = marks }
            }
            end = start + range.upperBound
        }
        project = copy
        return end
    }

    /// The section with this version in the place of the words, to look at. Nil if they read otherwise by now.
    public func tried(in project: Project) -> TriedWords? {
        var changed = project
        guard let end = try? take(in: &changed), let own = project.sections[words.section], let section = changed.sections[words.section],
              let first = words.parts.first, let last = words.parts.last,
              let start = own.position(of: first.block), let lastStart = own.position(of: last.block) else { return nil }
        var new: [Range<Int>] = [], going: [Range<Int>] = []
        for change in changes {
            guard case .block(let block) = change.place, let before = own.position(of: block), var place = section.position(of: block) else { return nil }
            for part in change.parts {
                let piece = Piece(part, in: change.was.string)
                let low = place + part.range.lowerBound
                if !piece.new.isEmpty { new.append((low + piece.new.lowerBound)..<(low + piece.new.upperBound)) }
                if !piece.old.isEmpty { going.append((before + piece.old.lowerBound)..<(before + piece.old.upperBound)) }
                place += part.new.length - part.range.count
            }
        }
        return TriedWords(
            section, insteadOf: own, at: (start + first.range.lowerBound)..<end, was: (start + first.range.lowerBound)..<(lastStart + last.range.upperBound),
            new: new, going: going
        )
    }

    /// The author's words that go and have nothing in their place. Nobody can see them in a sentence that reads well without them.
    public var leftOut: [String] {
        var gone: [String] = [], new: [String] = []
        for change in changes {
            for part in change.parts {
                let piece = Piece(part, in: change.was.string), added = piece.newWords(part)
                if piece.new.isEmpty, !piece.oldWords.isEmpty { gone.append(piece.oldWords) } else if !added.isEmpty { new.append(added) }
            }
        }
        // Words that only stand elsewhere are still there.
        return gone.filter { words in !new.contains { $0.onlyPlace(of: words) != nil || $0.localizedCaseInsensitiveCompare(words) == .orderedSame } }
    }

    /// What of a change is really other words, without the space or the word beside them that only came along.
    private struct Piece {
        /// In the paragraph as it was, and in what stands there now.
        var old: Range<Int>, new: Range<Int>
        var oldWords: String

        init(_ part: Project.NameChange.Part, in was: String) {
            let before = Array((was as NSString).substring(with: NSRange(part.range)).utf16), after = Array(part.new.string.utf16)
            func isSpace(_ unit: unichar) -> Bool { Unicode.Scalar(unit).map(\.properties.isWhitespace) ?? false }
            func isInWord(_ unit: unichar) -> Bool { Unicode.Scalar(unit).map { $0.properties.isAlphabetic || $0.properties.numericType != nil } ?? true }
            var old = 0..<before.count, new = 0..<after.count
            // Words that came in beside one that stays.
            if !before.isEmpty, after.count > before.count {
                if after.starts(with: before), !isInWord(before.last!) || !isInWord(after[before.count]) {
                    (old, new) = (before.count..<before.count, before.count..<after.count)
                } else if after.reversed().starts(with: before.reversed()), !isInWord(before[0]) || !isInWord(after[after.count - before.count - 1]) {
                    (old, new) = (0..<0, 0..<(after.count - before.count))
                }
            }
            while let first = new.first, isSpace(after[first]) { new = new.dropFirst() }
            while let last = new.last, isSpace(after[last]) { new = new.dropLast() }
            while let first = old.first, isSpace(before[first]) { old = old.dropFirst() }
            while let last = old.last, isSpace(before[last]) { old = old.dropLast() }
            oldWords = String(decoding: before[old], as: UTF16.self)
            self.old = (part.range.lowerBound + old.lowerBound)..<(part.range.lowerBound + old.upperBound)
            self.new = new
        }

        func newWords(_ part: Project.NameChange.Part) -> String { (part.new.string as NSString).substring(with: NSRange(new)) }
    }

    // MARK: Looks

    /// A new word has the look of what it replaces. That is wrong where an italic word only moved, so there both get theirs.
    private static func looks(from old: TextBlock, _ oldRange: Range<Int>, to new: TextBlock, _ newRange: Range<Int>, _ parts: [Project.NameChange.Part]) -> [(Range<Int>, Marks)] {
        var runs: [(range: Range<Int>, text: String, marks: Marks)] = [], position = 0
        for inline in old.inlines {
            let range = (position..<position + inline.length).clamped(to: oldRange)
            if case .text(let text, let marks) = inline, !range.isEmpty {
                runs.append((range, (text.string as NSString).substring(with: NSRange(location: range.lowerBound - position, length: range.count)), marks))
            }
            position += inline.length
        }
        guard Set(runs.map(\.marks)).count > 1, let usual = runs.max(by: { $0.range.count < $1.range.count })?.marks else { return [] }
        func words(_ block: TextBlock, _ range: Range<Int>) -> String { (block.plainText as NSString).substring(with: NSRange(range)) }
        let before = words(old, oldRange), after = words(new, newRange)
        var plain: [(Range<Int>, Marks)] = [], own: [(Range<Int>, Marks)] = []
        for run in runs where run.marks != usual {
            let changed = parts.filter { $0.range.overlaps(run.range) }, text = run.text.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            guard !changed.isEmpty, text.contains(where: \.isLetter), before.onlyPlace(of: text) != nil, let place = after.onlyPlace(of: text) else { continue }
            for part in changed {
                let growth = parts.filter { $0.range.upperBound <= part.range.lowerBound }.reduce(0) { $0 + $1.new.length - $1.range.count }
                plain.append(((part.range.lowerBound + growth)..<(part.range.lowerBound + growth + part.new.length), usual))
            }
            own.append(((newRange.lowerBound + place.lowerBound)..<(newRange.lowerBound + place.upperBound), run.marks))
        }
        return (plain + own).filter { !$0.0.isEmpty }
    }
}

extension ProjectSession {
    /// What Undo calls it.
    public static let wordingName = "Change wording"

    /// The author chose this version. It is one change like any other, with one undo. It isn't writing, so it doesn't count for the day.
    /// - Parameter place: their selection, which Undo brings back.
    /// - Returns: where the cursor goes.
    @discardableResult
    public func take(_ version: WordingVersion, at place: Place? = nil) throws -> Place? {
        endRun()
        return try change(Self.wordingName, at: place) { project, _ in
            let end = try version.take(in: &project)
            // Behind the words and not around them, or the next letter would take their place.
            return Place(section: version.section, range: end..<end)
        }
    }
}

extension WordingVersion { fileprivate var section: SectionID { words.section } }

/// A word, or one letter between words, or a sign for something the model doesn't see.
private struct Token: Hashable {
    /// What counts when two are compared. One kind of space is as good as another.
    var key: String
    /// As it stands in the text.
    var real: String
    /// It is in both, and nothing may touch it.
    var isFixed = false

    static func == (one: Token, other: Token) -> Bool { one.key == other.key }
    func hash(into hasher: inout Hasher) { hasher.combine(key) }
    var isSpace: Bool { key == " " }

    static func read(_ text: String, _ kept: [String: String]) -> [Token] {
        var tokens: [Token] = [], rest = text[...]
        while let sign = rest.firstMatch(of: /\[\d{1,6}\]|\s*⏎\s*/) {
            let name = String(sign.output), isLine = name.contains(SelectedWords.line)
            let end = isLine || kept[name] != nil ? sign.range.lowerBound : sign.range.upperBound
            tokens += words(String(rest[..<end]))
            if isLine { tokens.append(Token(key: "\u{2028}", real: "\u{2028}", isFixed: true)) } else if let real = kept[name] { tokens.append(Token(key: name, real: real, isFixed: true)) }
            rest = rest[sign.range.upperBound...]
        }
        return tokens + words(String(rest))
    }

    private static func words(_ text: String) -> [Token] {
        var tokens: [Token] = [], end = text.startIndex
        func between(_ range: Range<String.Index>) { for letter in text[range] { tokens.append(Token(key: letter.isWhitespace ? " " : String(letter), real: String(letter))) } }
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, word, _, _ in
            between(end..<word.lowerBound)
            tokens.append(Token(key: String(text[word]), real: String(text[word])))
            end = word.upperBound
        }
        between(end..<text.endIndex)
        return tokens
    }

    /// The smallest changes that make one of the other. Nil if that isn't possible without touching what is fixed.
    static func changes(from old: [Token], to new: [Token], at start: Int) -> [Project.NameChange.Part]? {
        let before = old.split(omittingEmptySubsequences: false, whereSeparator: \.isFixed).map(Array.init), after = new.split(omittingEmptySubsequences: false, whereSeparator: \.isFixed).map(Array.init)
        let fixed = old.filter(\.isFixed)
        guard before.count == after.count, fixed == new.filter(\.isFixed) else { return nil }
        var parts: [Project.NameChange.Part] = [], position = start
        for index in before.indices {
            guard let found = piece(from: before[index], to: after[index], at: position) else { return nil }
            parts += found
            position += before[index].reduce(0) { $0 + $1.real.utf16.count } + (index < fixed.count ? fixed[index].real.utf16.count : 0)
        }
        return parts
    }

    private static func piece(from old: [Token], to new: [Token], at start: Int) -> [Project.NameChange.Part]? {
        if old == new { return [] }
        // Words can't come where there is nothing to take their look from.
        if old.isEmpty { return nil }
        var isCut = Set<Int>(), isAdded = Set<Int>()
        for change in new.difference(from: old) {
            switch change {
            case .remove(let index, _, _): isCut.insert(index)
            case .insert(let index, _, _): isAdded.insert(index)
            }
        }
        var found: [(range: Range<Int>, new: String)] = [], index = 0, place = 0
        while index < old.count || place < new.count {
            let first = index
            var words = ""
            while index < old.count && isCut.contains(index) || place < new.count && isAdded.contains(place) {
                if index < old.count, isCut.contains(index) { index += 1 } else {
                    words += new[place].real
                    place += 1
                }
            }
            if first == index, words.isEmpty {
                index += 1
                place += 1
                continue
            }
            if first < index { found.append((first..<index, words)); continue }
            // Nothing goes, so the words come in with the space beside them, or with whatever else is there.
            let isFree = first > (found.last?.range.upperBound ?? 0)
            if isFree, old[first - 1].isSpace || first == old.count { found.append((first - 1..<first, old[first - 1].real + words)) } else if first < old.count {
                found.append((first..<first + 1, words + old[first].real))
                index += 1
                place += 1
            } else { found[found.count - 1].new += words }
        }
        var offsets = [start]
        for token in old { offsets.append(offsets.last! + token.real.utf16.count) }
        return found.map { .init(offsets[$0.range.lowerBound]..<offsets[$0.range.upperBound], ExactString($0.new)) }
    }
}
