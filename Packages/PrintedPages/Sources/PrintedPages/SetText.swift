import Foundation
import ProjectModel

/// One paragraph as it is set: its letters, how they look, and where each came from.
public struct SetText: Hashable, Sendable {
    public struct Look: Hashable, Sendable {
        var size = 12.0
        var isBold = false, isItalic = false, isUnderlined = false, isStruck = false, isSmallCapitals = false
        /// 1 for raised, -1 for lowered.
        var shift = 0
        /// Space added after each letter.
        var tracking = 0.0
        var language: LanguageTag = "en"
    }

    /// Letters that look the same and come from the same place.
    public struct Run: Hashable, Sendable {
        public var range: Range<Int>
        var look: Look
        /// Where the first letter stands in the author's paragraph, in UTF-16 units. Nil for what the app added, such as
        /// quotation marks and the number of a footnote.
        public var source: Int?
    }

    /// The author's paragraph. Nil for a title, a sign or a number.
    public var block: BlockID?
    public var section: SectionID?
    public private(set) var letters = ""
    public private(set) var runs: [Run] = []
    var language: LanguageTag = "en"
    var isRightToLeft = false

    public private(set) var length = 0

    mutating func add(_ words: String, _ look: Look, from source: Int?) {
        let count = words.utf16.count
        if count == 0 { return }
        letters += words
        if let last = runs.last, last.look == look, last.source.map({ $0 + last.range.count }) == source, (last.source == nil) == (source == nil) {
            runs[runs.count - 1].range = last.range.lowerBound..<length + count
        } else {
            runs.append(Run(range: length..<length + count, look: look, source: source))
        }
        length += count
    }

    /// The letters in a range of UTF-16 units.
    public func words(_ range: Range<Int>) -> String {
        let units = letters.utf16
        return String(decoding: units[units.index(units.startIndex, offsetBy: range.lowerBound)..<units.index(units.startIndex, offsetBy: range.upperBound)], as: UTF16.self)
    }

    /// The author's own letters in a range, without what the app added.
    public func authorsWords(_ range: Range<Int>) -> String {
        runs.filter { $0.source != nil }.map { words($0.range.clamped(to: range)) }.joined()
    }
}
