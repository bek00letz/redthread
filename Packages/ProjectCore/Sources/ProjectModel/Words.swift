import Foundation

/// The one way words are counted, for totals, targets and the writing history alike.
///
/// It follows the system's rules for where words begin, so it also works for languages written without spaces.
/// A hyphen inside a word does not make two of it.
package enum Words {
    /// Where each word begins, in UTF-16 units.
    package static func starts(in text: String) -> [Int] {
        let text = text as NSString
        var starts: [Int] = []
        var end = -1
        text.enumerateSubstrings(
            in: NSRange(location: 0, length: text.length), options: [.byWords, .substringNotRequired]
        ) { _, range, _, _ in
            let isJoined = end >= 0 && range.location == end + 1 && [0x2D, 0x2010, 0x2011].contains(text.character(at: end))
            if !isJoined { starts.append(range.location) }
            end = range.location + range.length
        }
        return starts
    }
}

extension TextBlock {
    /// Everything in the paragraph that counts: footnotes and captions too, but no hole, because its words are none of
    /// the book's.
    fileprivate var readText: String {
        inlinesOutsideHoles.reduce(into: "") { result, inline in
            switch inline {
            case .text(let text, _): result += text.string
            case .footnote(let footnote): result += "\n" + footnote.content.map(\.readText).joined(separator: "\n") + "\n"
            case .picture(let picture): result += "\n" + picture.caption.map(\.readText).joined(separator: "\n") + "\n"
            case .unknown: result += "\n"
            }
        }
    }
}

extension TextBlock {
    /// Words in the paragraph, its footnotes and its captions.
    public var wordCount: Int { Words.starts(in: readText).count }
}

extension ProjectSection {
    /// Words in the text, its footnotes and its captions. Titles and notes are not part of it.
    public var wordCount: Int { blocks.reduce(0) { $0 + $1.wordCount } }
}

/// How many words came and went.
public struct WordChange: Hashable, Sendable {
    public var added: Int
    public var removed: Int
    /// Words that came from outside the book: pasted, dropped, or from a file. Never part of `added`, so what counts as
    /// written can't grow by them. A day from before this was counted has none, which looks the same as nothing brought.
    public var brought: Int

    public init(added: Int = 0, removed: Int = 0, brought: Int = 0) {
        self.added = added
        self.removed = removed
        self.brought = brought
    }

    public static func + (left: WordChange, right: WordChange) -> WordChange {
        WordChange(added: left.added + right.added, removed: left.removed + right.removed, brought: left.brought + right.brought)
    }

    /// Whether the author wrote or deleted anything themselves.
    public var isWriting: Bool { added > 0 || removed > 0 }

    /// What it took to get from one text to the other, looking only at the part that differs.
    ///
    /// A word counts where it begins, so finishing or correcting one is not a new word. Added less removed
    /// is always exactly the difference in length.
    package init(from old: [TextBlock], to new: [TextBlock]) {
        let head = zip(old, new).prefix { $0 == $1 }.count
        let tail = zip(old[head...].reversed(), new[head...].reversed()).prefix { $0 == $1 }.count
        let (was, wordsBefore) = Self.read(old[head..<(old.count - tail)])
        let (now, wordsAfter) = Self.read(new[head..<(new.count - tail)])
        let start = zip(was, now).prefix { $0 == $1 }.count
        let end = zip(was[start...].reversed(), now[start...].reversed()).prefix { $0 == $1 }.count
        removed = wordsBefore.count { $0 >= start && $0 < was.count - end }
        added = wordsAfter.count { $0 >= start && $0 < now.count - end }
        // A space typed inside a word makes two of it without any word beginning in what was typed.
        brought = 0
        let missing = wordsAfter.count - wordsBefore.count - (added - removed)
        if missing > 0 { added += missing } else { removed -= missing }
    }

    /// Each paragraph on its own, exactly as `wordCount` does it, because what stands beside a word can change
    /// how the system divides it.
    private static func read(_ blocks: ArraySlice<TextBlock>) -> (text: [UInt16], words: [Int]) {
        var text: [UInt16] = [], words: [Int] = []
        for block in blocks {
            let read = block.readText
            words += Words.starts(in: read).map { $0 + text.count }
            text += read.utf16
            text.append(0x0A)
        }
        return (text, words)
    }
}
