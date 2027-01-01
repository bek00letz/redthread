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
    /// Where they are named, in reading order.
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

    public struct Spot: Hashable, Sendable {
        public var section: SectionID
        public var scene: Int
        public init(_ section: SectionID, _ scene: Int) { (self.section, self.scene) = (section, scene) }
    }
}

extension FactReading {
    /// - Parameter record: the one this was read with.
    public func appearances(_ record: StoryRecord) -> Appearances {
        struct Found { var words: [Passage] = [], isThere = false, isThemselves = false }
        var found: [Appearances.Spot: [Who: Found]] = [:], order: [(Appearances.Spot, Who)] = [], result = Appearances()
        for finder in finders {
            let page = finder.page
            let spot = Appearances.Spot(page.section, page.source.sceneInSection), isCue = page.kind == .cue
            // A voice from elsewhere is heard and not there.
            if [.heading, .sceneHeading, .transition].contains(page.kind) || isCue && page.isVoiceOver { continue }
            for (index, token) in page.tokens.enumerated() {
                guard let name = token.person else { continue }
                let stretch = page.stretches[token.stretch], speaks = isCue || !stretch.isQuoted && [.narrated, .spoken].contains(stretch.telling) && finder.isSaying(index, aloud: true)
                guard speaks || !stretch.isQuoted && (stretch.telling == .narrated || stretch.telling == .spoken && (finder.saying(at: index) == .told || finder.isSaying(index, aloud: false))) else { continue }
                guard name.isSure else {
                    result.perhaps[spot, default: []].formUnion(record.whoMayBeMeant(by: name.item))
                    continue
                }
                let who = Who.item(name.item)
                if found[spot]?[who] == nil { order.append((spot, who)) }
                var one = found[spot]?[who] ?? Found()
                one.words.append(page.passage(name.range))
                if !token.isPossessive { one.isThemselves = true }
                if speaks || [.action, .stageDirection].contains(page.kind) { one.isThere = true }
                found[spot, default: [:]][who] = one
            }
        }
        result.all = order.map { spot, who in
            let one = found[spot]![who]!
            return Appearance(who: who, section: spot.section, scene: spot.scene, words: one.words, isThere: one.isThere || one.words.count > 1 && one.isThemselves)
        }
        return result
    }
}

extension Page {
    /// "ILSE (V.O.)"
    fileprivate var isVoiceOver: Bool { text.uppercased().filter { !$0.isWhitespace }.contains("(V.O") }
}
