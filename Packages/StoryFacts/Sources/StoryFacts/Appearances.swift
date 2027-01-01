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
    /// They are there, and not only named. Whoever speaks is. Otherwise that takes being named twice, and once as themselves: "Tobin’s
    /// coat" can hang where Tobin is not. In a script whoever the action names is there as well.
    public var isThere: Bool
}

/// What the story tells of who is where.
public struct Appearances: Sendable {
    /// In reading order.
    public var all: [Appearance] = []
    /// Scenes in which somebody is named who may be one of several. Nobody can say then that one of them is away.
    public var perhaps: [Spot: Set<ItemID>] = [:]
    /// Scenes in which an "I" may be anybody who tells some of the book.
    public var unclear: Set<Spot> = []

    public struct Spot: Hashable, Sendable {
        public var section: SectionID
        public var scene: Int
        public init(_ section: SectionID, _ scene: Int) { (self.section, self.scene) = (section, scene) }
    }
}

extension FactReading {
    /// - Parameters:
    ///   - record: the one this was read with.
    ///   - narration: who tells it. Without it nobody is where only an "I" is.
    public func appearances(_ record: StoryRecord, _ narration: Narration = Narration()) -> Appearances {
        struct Found { var words: [Passage] = [], isThere = false, isThemselves = false }
        var found: [Appearances.Spot: [Who: Found]] = [:], order: [(Appearances.Spot, Who)] = [], result = Appearances()
        for (number, finder) in finders.enumerated() {
            let page = finder.page, spot = Appearances.Spot(page.section, page.source.sceneInSection), voice = narration.voice(ofPage: number)
            func add(_ who: Who, _ range: Range<Int>, isThemselves: Bool, isThere: Bool) {
                if found[spot]?[who] == nil { order.append((spot, who)) }
                var one = found[spot]?[who] ?? Found()
                one.words.append(page.passage(range))
                one.isThemselves = one.isThemselves || isThemselves
                one.isThere = one.isThere || isThere
                found[spot, default: [:]][who] = one
            }
            if voice == .unclear { result.unclear.insert(spot) }
            var named = finder.named()[...]
            for (index, token) in page.tokens.enumerated() {
                if let one = named.first, one.index == index {
                    named.removeFirst()
                    if one.name.isSure {
                        add(.item(one.name.item), one.name.range, isThemselves: one.isThemselves, isThere: one.speaks || [.action, .stageDirection].contains(page.kind))
                    } else {
                        result.perhaps[spot, default: []].formUnion(record.whoMayBeMeant(by: one.name.item))
                    }
                } else if case .told(let who) = voice, Narration.kinds.contains(page.kind), !page.source.isAside, page.isNarrator(index),
                          [.narrated, .spoken].contains(page.stretches[token.stretch].telling) {
                    add(who, token.range, isThemselves: page.value("subject", index) == "i", isThere: false)
                }
            }
        }
        result.all = order.map { spot, who in
            let one = found[spot]![who]!
            return Appearance(who: who, section: spot.section, scene: spot.scene, words: one.words, isThere: one.isThere || one.words.count > 1 && one.isThemselves)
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

extension Page {
    /// "ILSE (V.O.)"
    fileprivate var isVoiceOver: Bool { text.uppercased().filter { !$0.isWhitespace }.contains("(V.O") }
}
