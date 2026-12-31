import Foundation
import ProjectModel

/// One section with its older and its newer text in it at once, each change where it happened.
///
/// It is an ordinary section, so the page draws it like any other. The marks say which characters were cut since
/// and which were added. It is only to look at and must never become part of a project.
public struct MarkedSection: Hashable, Sendable {
    public enum Mark: Hashable, Sendable { case cut, added }

    public struct Stretch: Hashable, Sendable {
        public let mark: Mark
        /// Characters of the section as one text, as `ProjectSection.length` counts them.
        public let range: Range<Int>
    }

    public let section: ProjectSection
    /// In reading order. Neighbours of one kind are one stretch.
    public let stretches: [Stretch]
    /// Where a scene begins whose break is only in one of the two, as characters are counted above.
    public let sceneBreaks: [Int: Mark]
    /// The number of each footnote, in reading order. One that is still there has the number it has now, and one that
    /// was cut the one it had, so nothing after it is counted wrong.
    public let noteNumbers: [Int]
    /// Hardly anything of the older text is left, so marks would only be in the way of reading it.
    public let isMostlyRewritten: Bool

    /// The same section, before and after. Nil where it did not exist. Titles, notes and labels are the older ones.
    /// - Parameter notesBefore: how many footnotes the book had, and has now, before this section.
    public init?(from old: ProjectSection?, to new: ProjectSection?, notesBefore: (old: Int, new: Int) = (0, 0)) {
        guard let header = old?.header ?? new?.header else { return nil }
        var pages = Builder(), stretches: [Stretch] = [], sceneBreaks: [Int: Mark] = [:]
        var position = 0, words = (before: 0, after: 0, kept: 0)
        func add(_ block: TextBlock, _ marks: [(Mark?, Int)]) {
            for (mark, length) in marks {
                if let mark, length > 0 {
                    if let last = stretches.last, last.mark == mark, last.range.upperBound == position {
                        stretches[stretches.count - 1] = Stretch(mark: mark, range: last.range.lowerBound..<(position + length))
                    } else {
                        stretches.append(Stretch(mark: mark, range: position..<(position + length)))
                    }
                }
                position += length
            }
            // The line break, which carries no mark.
            position += 1
            pages.add(block)
        }
        func addWhole(_ passage: TextDifference.Passage, _ mark: Mark?) {
            switch passage {
            case .sceneBreak(let id):
                let sources = mark == .cut ? [old, new] : [new, old]
                guard let scene = sources.lazy.compactMap({ $0?.scenes.first { $0.id == id } }).first else { return }
                pages.begin(scene.header)
                // Nothing is drawn above the first words of a chapter, so there is nothing to mark.
                if let mark, position > 0 { sceneBreaks[position] = mark }
            case .paragraph(let block):
                let count = Token.words(block)
                if mark != .added { words.before += count }
                if mark != .cut { words.after += count }
                if mark == nil { words.kept += count }
                add(block, [(mark, block.length)])
            }
        }
        for piece in TextDifference(from: old, to: new).pieces {
            switch piece {
            case .same(let passage): addWhole(passage, nil)
            case .added(let passage): addWhole(passage, .added)
            case .removed(let passage): addWhole(passage, .cut)
            case .changed(.paragraph(let from), .paragraph(let to)):
                guard let mixed = Mixed(from: from, to: to) else {
                    addWhole(.paragraph(from), .cut)
                    addWhole(.paragraph(to), .added)
                    continue
                }
                words.before += Token.words(from)
                words.after += Token.words(to)
                words.kept += mixed.kept
                add(mixed.block, mixed.marks)
            case .changed(let from, let to):
                addWhole(from, .cut)
                addWhole(to, .added)
            }
        }
        section = pages.section(header)
        self.stretches = stretches
        noteNumbers = Self.numbers(section, stretches, notesBefore)
        self.sceneBreaks = sceneBreaks
        isMostlyRewritten = words.before > 0 && words.kept * 3 < max(words.before, words.after)
    }

    /// Whether anything can be marked at all.
    public var hasMarks: Bool { !stretches.isEmpty || !sceneBreaks.isEmpty }

    private static func numbers(_ section: ProjectSection, _ stretches: [Stretch], _ before: (old: Int, new: Int)) -> [Int] {
        var numbers: [Int] = [], before = before, position = 0, rest = stretches[...]
        for block in section.blocks {
            for inline in block.inlines {
                if case .footnote = inline {
                    while let first = rest.first, first.range.upperBound <= position { rest = rest.dropFirst() }
                    let mark = rest.first.flatMap { $0.range.contains(position) ? $0.mark : nil }
                    if mark != .added { before.old += 1 }
                    if mark != .cut { before.new += 1 }
                    numbers.append(mark == .cut ? before.old : before.new)
                }
                position += inline.length
            }
            position += 1
        }
        return numbers
    }

    /// Where something was cut and something else added right after it, or the other way round.
    public var joints: [Int] { zip(stretches, stretches.dropFirst()).filter { $0.range.upperBound == $1.range.lowerBound }.map { $1.range.lowerBound } }

    /// What happened to one character since.
    public func mark(at position: Int) -> Mark? { stretches.first { $0.range.contains(position) }?.mark }
}

/// Collects paragraphs into scenes. The older and the newer text can share identities, and on one page each needs its
/// own. A footnote whose words changed is there twice, and each has to open its own words.
private struct Builder {
    private var opening: [TextBlock] = []
    private var scenes: [(header: SceneHeader, blocks: [TextBlock])] = []
    private var usedBlocks: Set<BlockID> = [], usedScenes: Set<SceneID> = [], usedElements: Set<UUID> = []

    mutating func add(_ block: TextBlock) {
        var block = block
        if !usedBlocks.insert(block.id).inserted {
            block.header.id = BlockID(UUID())
            usedBlocks.insert(block.id)
        }
        if block.inlines.contains(where: \.isElement) {
            block = TextBlock(header: block.header, inlines: block.inlines.map { own($0) })
        }
        if scenes.isEmpty { opening.append(block) } else { scenes[scenes.count - 1].blocks.append(block) }
    }

    private mutating func own(_ inline: Inline) -> Inline {
        switch inline {
        case .footnote(var note):
            if !usedElements.insert(note.id.uuid).inserted { note.id = FootnoteID(UUID()) }
            return .footnote(note)
        case .picture(var picture):
            if !usedElements.insert(picture.id.uuid).inserted { picture.id = PictureID(UUID()) }
            return .picture(picture)
        case .text, .unknown: return inline
        }
    }

    mutating func begin(_ header: SceneHeader) {
        var header = header
        if !usedScenes.insert(header.id).inserted {
            header = SceneHeader(record: SceneRecord(id: SceneID(UUID()), title: header.record.title, note: header.record.note))
            usedScenes.insert(header.id)
        }
        scenes.append((header, []))
    }

    func section(_ header: SectionHeader) -> ProjectSection {
        ProjectSection(header: header, opening: opening, scenes: scenes.map { ProjectScene(header: $0.header, blocks: $0.blocks) })
    }
}

/// A word, or what stands between two words, with its looks.
private struct Token: Hashable {
    let pieces: [Inline]
    let isWord: Bool
    /// The pieces as the author sees them. What only the app knows about a letter is no change to it.
    private let seen: [Inline]

    init(pieces: [Inline], isWord: Bool) {
        self.pieces = pieces
        self.isWord = isWord
        seen = pieces.map { inline in
            guard case .text(let text, var marks) = inline else { return inline }
            marks.styles = marks.styles.filter(\.isLook)
            return .text(text, marks)
        }
    }

    static func == (one: Token, other: Token) -> Bool { one.isWord == other.isWord && one.seen == other.seen }

    func hash(into hasher: inout Hasher) {
        hasher.combine(isWord)
        hasher.combine(seen)
    }

    var length: Int { pieces.reduce(0) { $0 + $1.length } }

    static func words(_ block: TextBlock) -> Int { of(block).count(where: \.isWord) }

    /// Words as the language of the text has them, also where no spaces stand between them.
    static func of(_ block: TextBlock) -> [Token] {
        var tokens: [Token] = []
        for inline in block.inlines {
            guard case .text(let text, let marks) = inline else {
                tokens.append(Token(pieces: [inline], isWord: false))
                continue
            }
            let string = text.string as NSString
            func add(_ range: NSRange, isWord: Bool) {
                if range.length > 0 {
                    tokens.append(Token(pieces: [.text(ExactString(string.substring(with: range)), marks)], isWord: isWord))
                }
            }
            /// What is between words, letter by letter, so a comma that was added is just that.
            func addBetween(_ low: Int, _ high: Int) {
                var position = low
                while position < high {
                    let letter = string.rangeOfComposedCharacterSequence(at: position)
                    add(NSRange(location: position, length: min(letter.upperBound, high) - position), isWord: false)
                    position = letter.upperBound
                }
            }
            var end = 0
            string.enumerateSubstrings(in: NSRange(location: 0, length: string.length), options: [.byWords, .substringNotRequired]) { _, word, _, _ in
                addBetween(end, word.location)
                add(word, isWord: true)
                end = word.upperBound
            }
            addBetween(end, string.length)
        }
        return tokens
    }
}

/// One paragraph with the words of both states.
private struct Mixed {
    let block: TextBlock
    let marks: [(MarkedSection.Mark?, Int)]
    /// Words that are in both.
    let kept: Int

    /// - Returns: nil if the two are easier to read one after the other: when little is the same, or when the whole
    ///   paragraph looks different.
    init?(from old: TextBlock, to new: TextBlock) {
        guard old.header.with(new.id) == new.header else { return nil }
        let before = Token.of(old), after = Token.of(new)
        // Counted first, because comparing two long paragraphs with nothing in common would take long and show nothing.
        var counts: [Token: Int] = [:], shared = 0
        for token in before where token.isWord { counts[token, default: 0] += 1 }
        for token in after where token.isWord {
            if let left = counts[token], left > 0 {
                counts[token] = left - 1
                shared += 1
            }
        }
        let most = max(before.count(where: \.isWord), after.count(where: \.isWord))
        if most > 0, shared * 3 < most { return nil }

        var isCut = Set<Int>(), isAdded = Set<Int>()
        for change in after.difference(from: before) {
            switch change {
            case .remove(let index, _, _): isCut.insert(index)
            case .insert(let index, _, _): isAdded.insert(index)
            }
        }
        var runs: [(cut: [Token], added: [Token], same: [Token])] = [([], [], [])]
        var index = 0, place = 0
        while index < before.count || place < after.count {
            let isSame = !(index < before.count && isCut.contains(index)) && !(place < after.count && isAdded.contains(place))
            if !isSame, !runs[runs.count - 1].same.isEmpty { runs.append(([], [], [])) }
            if index < before.count, isCut.contains(index) {
                runs[runs.count - 1].cut.append(before[index])
                index += 1
            } else if place < after.count, isAdded.contains(place) {
                runs[runs.count - 1].added.append(after[place])
                place += 1
            } else {
                runs[runs.count - 1].same.append(after[place])
                index += 1
                place += 1
            }
        }
        // A space between two changed words belongs to the change. Otherwise "a red boat" and "the old ship" would be
        // shown word by word, all mixed up.
        var joined: [(cut: [Token], added: [Token], same: [Token])] = []
        for run in runs {
            if let last = joined.last, !(last.cut.isEmpty && last.added.isEmpty), !last.same.contains(where: \.isWord) {
                joined[joined.count - 1] = (last.cut + last.same + run.cut, last.added + last.same + run.added, run.same)
            } else {
                joined.append(run)
            }
        }
        var inlines: [Inline] = [], marks: [(MarkedSection.Mark?, Int)] = [], kept = 0
        for run in joined {
            for (mark, tokens) in [(.cut, run.cut), (.added, run.added), (nil, run.same)] as [(MarkedSection.Mark?, [Token])] {
                inlines += tokens.flatMap(\.pieces)
                marks.append((mark, tokens.reduce(0) { $0 + $1.length }))
            }
            kept += run.same.count(where: \.isWord)
        }
        block = TextBlock(header: old.header, inlines: inlines)
        self.marks = marks
        self.kept = kept
    }
}

extension BlockHeader {
    fileprivate func with(_ id: BlockID) -> BlockHeader {
        var copy = self
        copy.id = id
        return copy
    }
}
