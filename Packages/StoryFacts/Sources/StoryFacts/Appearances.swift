import ProjectModel
import StoryMemory
import StoryTime

/// Somebody the story names in one scene while it tells what happens there. What people say, write, dream or remember is left out,
/// and so is anybody who may be somebody else. This is the one answer to who is in a scene, for everything that asks.
public struct Appearance: Hashable, Sendable {
    public var who: Who
    public var section: SectionID
    /// Which scene of the section, counted from 1. 0 is what stands before the first one.
    public var scene: Int
    /// Where they are named, in reading order. For whoever tells it, where they say "I" or "my".
    public var words: [Passage]
    /// They are there, and not only named. Whoever speaks or does something is. Otherwise that takes being named twice, and once as
    /// themselves: "Tobin’s coat" can hang where Tobin is not. In a script whoever the action names is there as well.
    public var isThere: Bool
    /// The sentence that says best what they do there: if there is one, the first in which they do something.
    public var sentence: Passage
}

/// Somebody is in a place, comes there or leaves it, in the words of the story.
public struct Whereabout: Hashable, Sendable {
    public var place: ItemID
    /// Who, if the words say for certain. A scene heading says only where it is.
    public var who: Who?
    /// The sentence that says so.
    public var words: Passage
}

/// What the story tells of who is where.
public struct Appearances: Sendable {
    /// In reading order.
    public var all: [Appearance] = []
    /// Scenes in which somebody is named who may be one of several. Nobody can say then that one of them is away.
    public var perhaps: [Spot: Set<ItemID>] = [:]
    /// Scenes in which an "I" may be anybody who tells some of the book.
    public var unclear: Set<Spot> = []
    /// Where somebody is in each scene, in reading order.
    public var places: [Spot: [Whereabout]] = [:]

    public struct Spot: Hashable, Sendable {
        public var section: SectionID
        public var scene: Int
        public init(_ section: SectionID, _ scene: Int) { (self.section, self.scene) = (section, scene) }
    }
}

extension FactReading {
    /// - Parameter record: the one this was read with.
    public func appearances(_ record: StoryRecord) -> Appearances {
        struct Found { var words: [Passage] = [], isThere = false, isThemselves = false, best: (sentence: Passage, does: Finder.Does)? }
        var found: [Appearances.Spot: [Who: Found]] = [:], order: [(Appearances.Spot, Who)] = [], result = Appearances()
        for (number, finder) in finders.enumerated() {
            let page = finder.page, spot = Appearances.Spot(page.section, page.source.sceneInSection), voice = narration.voice(ofPage: number)
            func add(_ who: Who, at index: Int, _ range: Range<Int>, isThemselves: Bool, isThere: Bool) {
                if found[spot]?[who] == nil { order.append((spot, who)) }
                var one = found[spot]?[who] ?? Found()
                one.words.append(page.passage(range))
                one.isThemselves = one.isThemselves || isThemselves
                one.isThere = one.isThere || isThere
                let does = finder.does(index)
                if one.best.map({ $0.does < does }) ?? true { one.best = (does == .speaks ? page.speech(before: index) : page.sentence(of: index), does) }
                found[spot, default: [:]][who] = one
            }
            if voice == .unclear { result.unclear.insert(spot) }
            for one in finder.whereabouts() { result.places[spot, default: []].append(one) }
            var named = finder.named()[...]
            for (index, token) in page.tokens.enumerated() {
                if let one = named.first, one.index == index {
                    named.removeFirst()
                    if one.name.isSure {
                        add(.item(one.name.item), at: index, one.name.range, isThemselves: one.isThemselves, isThere: one.speaks || [.action, .stageDirection].contains(page.kind) || finder.isDoingSomething(index))
                    } else {
                        result.perhaps[spot, default: []].formUnion(record.whoMayBeMeant(by: one.name.item))
                    }
                } else if case .told(let who) = voice, Narration.kinds.contains(page.kind), !page.source.isAside, page.isNarrator(index),
                          [.narrated, .spoken].contains(page.stretches[token.stretch].telling) {
                    add(who, at: index, token.range, isThemselves: page.value("subject", index) == "i", isThere: false)
                }
            }
        }
        result.all = order.map { spot, who in
            let one = found[spot]![who]!
            return Appearance(who: who, section: spot.section, scene: spot.scene, words: one.words, isThere: one.isThere || one.words.count > 1 && one.isThemselves, sentence: one.best!.sentence)
        }
        return result
    }
}

extension Finder {
    /// Whom the story itself names here. What people say, write, dream or remember is left out.
    func named() -> [(index: Int, name: Named, isThemselves: Bool, speaks: Bool)] {
        let isCue = page.kind == .cue
        // A voice from elsewhere is heard and not there.
        if [.heading, .sceneHeading, .transition].contains(page.kind) || isCue && page.isVoiceOver { return [] }
        return page.tokens.enumerated().compactMap { index, token in
            guard let name = token.person else { return nil }
            let stretch = page.stretches[token.stretch], speaks = isCue || !stretch.isQuoted && [.narrated, .spoken].contains(stretch.telling) && isSaying(index, aloud: true)
            guard speaks || !stretch.isQuoted && (stretch.telling == .narrated || stretch.telling == .spoken && (saying(at: index) == .told || isSaying(index, aloud: false))) else { return nil }
            return (index, name, !token.isPossessive, speaks)
        }
    }
}

extension Finder {
    /// How much a sentence says of what somebody does.
    enum Does: Int, Comparable {
        /// "He looked at Ilse"
        case nothing
        /// "“No,” said Ilse"
        case speaks
        /// "Ilse was tired", "Ilse and Tobin"
        case isSomething
        /// "It was late when Ilse took the oars"
        case something
        /// "Ilse took the oars"
        case somethingFirst
        static func < (one: Self, two: Self) -> Bool { one.rawValue < two.rawValue }
    }

    /// What whoever stands here does, as the story itself tells it.
    func does(_ index: Int) -> Does {
        guard !page.tokens[index].isPossessive, page.value("possessive", index) == nil, page.value("object", index) == nil || page.value("subject", index) != nil,
              let saying = saying(at: index) else { return .nothing }
        // "Ilse hung up the coat and said nothing": what she says about herself is said by her, and that she does it is told.
        let own = page.tokens[index].person.map { Who.item($0.item) } ?? narrator
        guard saying == .told || own != nil && saying == .said(by: own) && !page.stretches[page.tokens[index].stretch].isQuoted else { return .nothing }
        var next = index + 1
        while page.has("adverb", next) { next += 1 }
        if page.tokens[index].person != nil ? isSaying(index, aloud: true) : page.has("speak", next) || page.has("speak", index - 1) { return .speaks }
        if page.has("claim", next) { return .speaks }
        guard opensClause(index) || isAfterOpening(index) else { return .nothing }
        guard next < page.tokens.count, page.tokens[next].stretch == page.tokens[index].stretch, joins(next), page.tokens[next].name == nil,
              !["be", "have", "boundary", "and", "preposition", "to", "subject", "possessive"].contains(where: { page.has($0, next) }) else { return .isSomething }
        // Near the beginning of its sentence, which is then mostly short and about them.
        return index - (page.tokens.indices.first { page.stretches[page.tokens[$0].stretch].sentence == page.stretches[page.tokens[index].stretch].sentence } ?? index) < 4 ? .somethingFirst : .something
    }

    /// "In the morning Ilse", "After the long winter Ilse": only when or where stands before her.
    private func isAfterOpening(_ index: Int) -> Bool {
        let first = page.stretch(of: index).lowerBound
        guard index - first > 1, index - first < 6, page.has("preposition", first) || page.has("atPlace", first), (first + 1...index).allSatisfy(joins) else { return false }
        return (first + 1..<index - 1).allSatisfy { at in ["article", "possessive", "describing", "beforeName", "number"].contains { page.has($0, at) } }
    }

    /// Whether somebody must be there, because the story itself tells what they do: "In the morning Ilse walked down to Vell." Having,
    /// being, not doing and living somewhere say nothing about where they are now, and neither does a "he" or "she" on its own.
    func isDoingSomething(_ index: Int) -> Bool {
        does(index) >= .something && !(index + 1...index + 3).contains { page.has("lasting", $0) || page.has("not", $0) }
    }
}

extension Page {
    /// The whole sentence, and what is said before it: “Never!” with “cried Ilse.”
    fileprivate func speech(before index: Int) -> Passage {
        let own = sentence(of: index), stretch = tokens[index].stretch
        guard stretch > 0, stretches[stretch - 1].isQuoted, stretches[stretch - 1].sentence != stretches[stretch].sentence,
              let said = tokens.lastIndex(where: { $0.stretch == stretch - 1 }) else { return own }
        return passage(sentence(of: said).range.lowerBound..<own.range.upperBound)
    }

    /// "ILSE (V.O.)"
    fileprivate var isVoiceOver: Bool { text.uppercased().filter { !$0.isWhitespace }.contains("(V.O") }
}
