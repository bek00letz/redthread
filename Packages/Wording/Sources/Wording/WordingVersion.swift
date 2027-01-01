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

    /// The words as they are and as they would be, on one page with the changes marked, as an older version is shown.
    public func marked(in project: Project) -> MarkedSection? {
        var changed = project
        guard (try? take(in: &changed)) != nil, let old = project.sections[words.section], let new = changed.sections[words.section] else { return nil }
        func only(_ section: ProjectSection, _ project: Project) -> ProjectSection? {
            let blocks = words.parts.compactMap { part -> TextBlock? in
                guard let block = section.block(part.block), let start = section.position(of: part.block), let before = old.block(part.block) else { return nil }
                let range = (start + part.range.lowerBound)..<(start + part.range.upperBound + block.length - before.length)
                return try? TextBlock(header: block.header, inlines: project.copy(range, in: words.section).lines.flatMap(\.inlines))
            }
            return blocks.count == words.parts.count ? ProjectSection(header: section.header, opening: blocks) : nil
        }
        return MarkedSection(from: only(old, project), to: only(new, changed))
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
    public func take(_ version: WordingVersion, at place: Place? = nil) throws {
        endRun()
        try change(Self.wordingName, at: place) { project, _ in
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
