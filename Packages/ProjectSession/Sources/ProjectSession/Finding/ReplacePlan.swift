import Foundation
import ProjectModel

/// What replacing would do, worked out before anything is done. The list shows exactly this, and exactly this is done.
public struct ReplacePlan: Sendable {
    public let result: FindResult
    /// What to put there. Nothing means that the words are taken out.
    public let words: String
    /// What the author unticked.
    public let leftOut: Set<FindMatch.ID>
    /// The new words for each spelling that was found.
    private let new: [ExactString]
    /// How many places will change.
    public let count: Int

    public init(_ result: FindResult, with words: String, leftOut: Set<FindMatch.ID> = []) {
        // A paragraph stays one, whatever was pasted. And what stands for a footnote can't be typed.
        let words = String(String.UnicodeScalarView(words.unicodeScalars.filter { $0 != "\u{FFFC}" }.map {
            $0.properties.generalCategory == .control || $0 == "\u{2028}" || $0 == "\u{2029}" ? " " : $0
        }))
        self.result = result
        self.words = words
        self.leftOut = leftOut
        let new = result.spellings.map { found in
            ExactString(result.query.matchesCase ? words : Self.keepingCapitals(of: found.words, in: words, found.language, wanted: result.query.words))
        }
        self.new = new
        let changes = zip(result.spellings, new).map { ExactString($0.words) != $1 }
        count = result.matches.count { changes[$0.spelling] && (leftOut.isEmpty || !leftOut.contains($0.id)) }
    }

    /// Some words already are what they would become.
    public func isAlreadySo(_ match: FindMatch) -> Bool { ExactString(result.spellings[match.spelling].words) == new[match.spelling] }
    public func changes(_ match: FindMatch) -> Bool { !isAlreadySo(match) && !leftOut.contains(match.id) }
    public func newWords(for match: FindMatch) -> String { new[match.spelling].string }

    /// Every spelling that will change, once each, and what it becomes. This says in one line what happens to all of them.
    public var spellings: [(old: String, new: String)] {
        var seen: Set<ExactString> = []
        return zip(result.spellings, new).compactMap { found, new in
            let old = ExactString(found.words)
            return old != new && seen.insert(old).inserted ? (found.words, new.string) : nil
        }
    }

    /// For `Project.rename`, which makes all of them or none.
    public var changes: [Project.NameChange] {
        var all: [Project.NameChange] = [], last: FoundText?
        for match in result.matches where changes(match) {
            let part = Project.NameChange.Part(match.range, new[match.spelling])
            if last === match.text { all[all.count - 1].parts.append(part) } else {
                all.append(.init(match.text.place, was: match.text.text, parts: [part]))
                last = match.text
            }
        }
        return all
    }

    /// A capital stays a capital: "Tide" becomes "Wave" and "TIDE" becomes "WAVE" when "tide" is replaced with "wave". A
    /// capital the author typed is never taken away.
    /// - Parameter wanted: what was typed to be found. If that is all capitals it is a word of its own, such as an
    ///   abbreviation, and says nothing about what comes in its place.
    static func keepingCapitals(of found: String, in new: String, _ language: LanguageTag, wanted: String) -> String {
        func isAllCapitals(_ text: String) -> Bool {
            let cased = text.filter(\.isCased)
            return cased.count > 1 && cased.allSatisfy(\.isUppercase)
        }
        let locale = Locale(identifier: language.name.string)
        if isAllCapitals(found) { return isAllCapitals(wanted) ? new : new.uppercased(with: locale) }
        guard found.first(where: { $0.isLetter || $0.isNumber })?.isUppercase == true,
              let first = new.firstIndex(where: { $0.isLetter || $0.isNumber }), new[first].isLowercase else { return new }
        return new[..<first] + String(new[first]).capitalized(with: locale) + new[new.index(after: first)...]
    }
}

/// The sentence something was found in, in three pieces so that the middle one can be marked.
public struct FoundSentence: Hashable, Sendable {
    public var before: String
    public var words: String
    public var after: String
    public var state = State.found

    public enum State: Hashable, Sendable {
        /// As it is.
        case found
        /// The words are the new ones.
        case new
        /// The words are the old ones, which will be gone without anything in their place.
        case takenOut
    }

    /// - Parameters:
    ///   - lead: about how many characters may stand before the words, so that they are seen in a narrow list.
    ///   - plan: shows the sentence as it will be. What is left out in it stays as it is.
    public init(_ index: Int, in result: FindResult, _ plan: ReplacePlan? = nil, lead: Int = 28) {
        let match = result.matches[index]
        var changes: [Change] = []
        if let plan {
            // Others in the same sentence are never far.
            for step in [-1, 1] {
                var next = index + step
                while result.matches.indices.contains(next), case let other = result.matches[next], other.text === match.text,
                      abs(other.range.lowerBound - match.range.lowerBound) <= Self.reach * 2 {
                    if plan.changes(other) { changes.append((other.range, plan.newWords(for: other))) }
                    next += step
                }
            }
            if plan.changes(match) { changes.append((match.range, plan.newWords(for: match))) }
        }
        self.init(around: match.range, in: match.text.text, changes, lead: lead)
    }

    /// Words at a place in a text, and what comes there instead.
    public typealias Change = (range: Range<Int>, new: String)

    /// The sentence as it will be once some words in the text are others.
    /// - Parameter changes: in any order. Those outside the sentence don't matter.
    public init(around range: Range<Int>, in text: ExactString, _ changes: [Change], lead: Int = 28) {
        let text = text.string as NSString, sentence = Self.sentence(around: range, in: text)
        let changes = changes.sorted { $0.range.lowerBound < $1.range.lowerBound }
        func words(_ part: Range<Int>) -> String {
            var words = "", position = part.lowerBound
            for change in changes where change.range.lowerBound >= position && change.range.upperBound <= part.upperBound {
                words += text.substring(with: NSRange(position..<change.range.lowerBound)) + change.new
                position = change.range.upperBound
            }
            return Self.line(words + text.substring(with: NSRange(position..<part.upperBound)))
        }
        before = Self.end(of: words(sentence.lowerBound..<range.lowerBound), lead)
        let new = changes.first { $0.range == range }?.new
        state = new.map { $0.isEmpty ? .takenOut : .new } ?? .found
        self.words = state == .new ? new ?? "" : Self.line(text.substring(with: NSRange(range)))
        after = words(range.upperBound..<sentence.upperBound)
        trim()
    }

    /// The sentence around words that something else than a search has found.
    /// - Parameter text: the paragraph the range is in.
    public init(around range: Range<Int>, in text: ExactString, lead: Int = .max) {
        let text = text.string as NSString
        let range = min(range.lowerBound, text.length)..<min(range.upperBound, text.length), sentence = Self.sentence(around: range, in: text)
        func words(_ range: Range<Int>) -> String { Self.line(text.substring(with: NSRange(range))) }
        before = Self.end(of: words(sentence.lowerBound..<range.lowerBound), lead)
        self.words = words(range)
        after = words(range.upperBound..<sentence.upperBound)
        trim()
    }

    private mutating func trim() {
        while before.first?.isWhitespace == true { before.removeFirst() }
        while after.last?.isWhitespace == true { after.removeLast() }
    }

    /// How far a sentence is looked for on either side.
    private static let reach = 300

    /// A whole chapter can be one paragraph, so only what is near is read.
    private static func sentence(around range: Range<Int>, in text: NSString) -> Range<Int> {
        let low = text.rangeOfComposedCharacterSequence(at: max(0, range.lowerBound - reach)).location
        let far = min(text.length, range.upperBound + reach)
        let high = far == text.length ? far : text.rangeOfComposedCharacterSequence(at: far).location
        var found = range
        text.enumerateSubstrings(in: NSRange(low..<high), options: [.bySentences, .substringNotRequired]) { _, sentence, _, stop in
            let end = sentence.location + sentence.length
            if end <= range.lowerBound { return }
            if sentence.location >= range.upperBound { return stop.pointee = true }
            found = min(found.lowerBound, sentence.location)..<max(found.upperBound, end)
        }
        return found
    }

    /// One line, without what stands for a footnote.
    private static func line(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter { $0 != "\u{FFFC}" }.map { $0 == "\u{2028}" || $0 == "\t" ? " " : $0 }))
    }

    private static func end(of text: String, _ count: Int) -> String {
        guard text.count > count else { return text }
        let end = text.suffix(count)
        // From a whole word on, if there is one.
        let start = end.firstIndex(of: " ").map { end.index(after: $0) }
        return "…" + (start.map { $0 < end.endIndex ? end[$0...] : end } ?? end)
    }
}
