import ProjectModel
import ProjectSession
import StoryMemory

/// Where words that were read are now.
public struct FollowedPassage: Hashable, Sendable {
    /// The same words in the text as it is now. Nil when they are gone, or when nobody can tell which ones they are.
    public var passage: Passage?
    public var section: SectionID?
    /// The paragraph was changed after it was read, so what is said about it is being read again.
    public var isBeingReadAgain: Bool
}

/// Leads from the text a reading is about to the text as it is now.
///
/// It compares the two instead of listening to every edit. So it holds for undo, for replacing everywhere and for a
/// chapter that moved, and it can't drift. Sections that are the same are not looked at.
struct Follower {
    private struct Home { var section: SectionID; var block: TextBlock }

    private let homes: [BlockID: SectionID]
    private let old: Project
    private let now: Project
    /// Every paragraph of the sections that changed, as they are now.
    private var changed: [BlockID: Home] = [:]
    private var changedSections: Set<SectionID> = []

    init(from reading: BookReading, to now: Project) {
        homes = reading.homes
        old = reading.project
        self.now = now
        for (id, section) in now.sections where !section.reads(as: reading.project.sections[id]) {
            changedSections.insert(id)
            for block in section.everyBlock { changed[block.id] = Home(section: id, block: block) }
        }
    }

    func follow(_ passage: Passage) -> FollowedPassage {
        let gone = FollowedPassage(passage: nil, section: nil, isBeingReadAgain: true)
        guard let home = homes[passage.block],
              let before = old.sections[home]?.everyBlock.first(where: { $0.id == passage.block }), before.reads(passage)
        else { return gone }
        // A section that didn't change still has it, wherever the section is now.
        if now.sections[home] != nil, !changedSections.contains(home) {
            return FollowedPassage(passage: passage, section: home, isBeingReadAgain: false)
        }
        if let found = changed[passage.block] {
            if found.block.inlines == before.inlines {
                return FollowedPassage(passage: passage, section: found.section, isBeingReadAgain: false)
            }
            if let range = Self.follow(passage, from: Array(before.plainText.utf16), at: passage.range, to: Array(found.block.plainText.utf16)) {
                return FollowedPassage(passage: passage.moved(to: passage.block, range), section: found.section, isBeingReadAgain: true)
            }
        }
        // Split or joined: the words are in a paragraph beside it now.
        return acrossParagraphs(passage, home) ?? gone
    }

    private func acrossParagraphs(_ passage: Passage, _ home: SectionID) -> FollowedPassage? {
        guard let before = old.sections[home]?.blocks, let after = now.sections[home]?.blocks else { return nil }
        let same = zip(before, after).prefix { $0 == $1 }.count
        let sameAtEnd = zip(before.reversed(), after.reversed()).prefix(min(before.count, after.count) - same).prefix { $0 == $1 }.count
        func text(_ blocks: ArraySlice<TextBlock>) -> (text: [UInt16], starts: [Int]) {
            blocks.reduce(into: ([], [])) { result, block in
                result.1.append(result.0.count)
                result.0 += Array(block.plainText.utf16) + [10]
            }
        }
        let blocks = before[same..<(before.count - sameAtEnd)], found = after[same..<(after.count - sameAtEnd)]
        guard let index = blocks.firstIndex(where: { $0.id == passage.block }) else { return nil }
        let (one, starts) = text(blocks), (two, newStarts) = text(found)
        let start = starts[index - blocks.startIndex]
        let range = (start + passage.range.lowerBound)..<(start + passage.range.upperBound)
        guard let moved = Self.follow(passage, from: one, at: range, to: two),
              let number = newStarts.lastIndex(where: { $0 <= moved.lowerBound }) else { return nil }
        let block = found[found.startIndex + number], offset = newStarts[number]
        guard moved.upperBound - offset <= block.length else { return nil }
        return FollowedPassage(
            passage: passage.moved(to: block.id, (moved.lowerBound - offset)..<(moved.upperBound - offset)), section: home, isBeingReadAgain: true
        )
    }

    /// The words are where they were, counted from the beginning or from the end. Between those, where the change was,
    /// they have to be the only ones like them.
    private static func follow(_ passage: Passage, from old: [UInt16], at range: Range<Int>, to new: [UInt16]) -> Range<Int>? {
        guard range.upperBound <= old.count else { return nil }
        let shared = min(old.count, new.count)
        let head = zip(old, new).prefix { $0 == $1 }.count
        if range.upperBound <= head { return range }
        let tail = zip(old.reversed(), new.reversed()).prefix(shared - head).prefix { $0 == $1 }.count
        if range.lowerBound >= old.count - tail {
            let shift = new.count - old.count
            return (range.lowerBound + shift)..<(range.upperBound + shift)
        }
        let words = Array(old[range]), isInside = range.lowerBound >= head && range.upperBound <= old.count - tail
        let before = isInside ? Array(old[head..<(old.count - tail)]) : old, after = isInside ? Array(new[head..<(new.count - tail)]) : new
        guard !words.isEmpty, places(of: words, in: before).count == 1 else { return nil }
        let found = places(of: words, in: after)
        guard found.count == 1 else { return nil }
        let start = found[0] + (isInside ? head : 0)
        return start..<(start + words.count)
    }

    /// The first two places. More make no difference.
    private static func places(of words: [UInt16], in text: [UInt16]) -> [Int] {
        guard text.count >= words.count else { return [] }
        var found: [Int] = []
        for start in 0...(text.count - words.count) where text[start] == words[0] && text[start..<(start + words.count)].elementsEqual(words) {
            found.append(start)
            if found.count == 2 { break }
        }
        return found
    }
}

extension Passage {
    fileprivate func moved(to block: BlockID, _ range: Range<Int>) -> Passage {
        var result = self
        result.block = block
        result.range = range
        return result
    }
}

extension TextBlock {
    /// Whether these words are in it at this place. A card can be from an earlier reading than the one that is followed.
    fileprivate func reads(_ passage: Passage) -> Bool {
        let text = plainText.utf16
        guard let start = text.index(text.startIndex, offsetBy: passage.range.lowerBound, limitedBy: text.endIndex),
              let end = text.index(start, offsetBy: passage.range.count, limitedBy: text.endIndex) else { return false }
        return text[start..<end].elementsEqual(passage.quote.string.utf16)
    }
}

extension ProjectSection {
    /// Whether it has the same words in the same paragraphs. Its title, notes, labels and targets are nothing to read.
    func reads(as other: ProjectSection?) -> Bool {
        guard let other else { return false }
        return header.role == other.header.role && header.language == other.header.language && header.world == other.header.world
            && opening == other.opening
            && scenes.count == other.scenes.count && zip(scenes, other.scenes).allSatisfy { $0.blocks == $1.blocks }
    }
}

extension Decision {
    /// Whether it can change what is read out of the book. Where somebody stands on a board can't, nor how a word is
    /// spelled, so moving a card or ignoring a word reads nothing again.
    fileprivate var isForReading: Bool { ![.standsAt, .died, .spelledRight].contains(kind) }
}

extension Project {
    /// Whether both have the same text to read, in the same order.
    func readsTheSame(as other: Project) -> Bool {
        language == other.language && form == other.form && outline == other.outline && sections.count == other.sections.count
            && sections.allSatisfy { $1.reads(as: other.sections[$0]) }
    }

    /// Whether the author has said the same things about it.
    func saysTheSame(as other: Project) -> Bool {
        (decisions == other.decisions || decisions.filter(\.isForReading) == other.decisions.filter(\.isForReading)) && items == other.items && worlds == other.worlds && findingRules == other.findingRules && kinds == other.kinds
            && kindAssignments == other.kindAssignments
    }
}

extension BookReader {
    /// Whose name these words are, or the caret is in. Nil for words such as "her father", which are nobody's name.
    public func name(at place: ProjectSession.Place) -> ItemID? {
        guard let reading, let section = session.project.sections[place.section], section.length >= place.range.upperBound else { return nil }
        let start = section.location(at: place.range.lowerBound), words = start.offset...(start.offset + place.range.count)
        return reading.record.entities.first { entity in
            entity.isNamed && entity.mentions.contains { mention in
                guard mention.passage.block == start.block, mention.passage.quote.string.first?.isUppercase == true || entity.isCalled(mention.passage.quote.string), let now = self.place(of: mention.passage).passage else { return false }
                return now.block == start.block && now.range.lowerBound <= words.lowerBound && words.upperBound <= now.range.upperBound
            }
        }?.id
    }
}

extension BookReading {
    /// Somebody whose identity went with their old name, found by one of their names.
    public func found(_ id: ItemID, called name: String) -> ItemID? {
        project.worlds.lazy.map { record.whoIsNow(id, called: ExactString(name), in: $0.id, project) }.first { record.entity($0) != nil }
    }
}
