import ProjectModel
import StoryFacts
import StoryMemory
import StoryTime

/// One scene of the book as it was read, and who is in it.
public struct StoryScene: Sendable, Identifiable {
    /// Nil for what stands before the first scene of a chapter, which is a scene of its own to whoever reads it.
    public let scene: SceneID?
    public let section: SectionID
    /// It waits for a place in the book.
    public let isLoose: Bool
    /// Whoever is there, in the order they come. Whoever tells the book by "I" is somebody too: an item if the book says who,
    /// and otherwise `Who.narrator`, the same one in every scene they tell.
    public let who: [Who]
    /// Where the story names somebody in it, also if it does no more than that. For whoever tells it, where they say "I".
    public let words: [Who: [Passage]]
    /// The sentence that says best what each of them does there.
    public let sentence: [Who: Passage]
    /// Where somebody is, as the words say it, in reading order.
    public let places: [Whereabout]
    /// Somebody is named who may be one of these. Nobody can say that they are away.
    public let perhaps: Set<ItemID>
    /// Who may be the "I" in this one: whoever tells some of the book, where it isn't clear who tells this. And where somebody without a
    /// name tells it, everybody that one never meets. Nobody can say that they are away.
    public let mayTell: Set<Who>
    /// Nothing was looked for, because the rules don't know its language.
    public let isUnread: Bool
    /// The words that say it goes back in time, such as "Nine years earlier".
    public let goesBack: Passage?

    public var id: String { scene?.description ?? "before \(section)" }

    /// Whether the story says nothing of them here, for certain.
    public func isWithout(_ one: Who) -> Bool {
        guard !isUnread, words[one] == nil, !mayTell.contains(one) else { return false }
        if case .item(let id) = one { return !perhaps.contains(id) }
        return true
    }
}

extension StoryScene {
    /// Every scene that tells of something, as the book tells them, and those without a place in it at the end.
    static func all(_ project: Project, _ record: StoryRecord, _ timeline: Timeline, _ facts: FactReading) -> [StoryScene] {
        let found = facts.appearances(record), narration = facts.narration, tellers = Set(narration.tellers.map(\.who)), bySpot = Dictionary(grouping: found.all) { Appearances.Spot($0.section, $0.scene) }
        let times = Dictionary(grouping: timeline.moments.compactMap(\.expression), by: \.passage.block)
        let unnamed = tellers.filter { $0.item == nil }, everybody = Set(found.all.map(\.who)).subtracting(tellers)
        let strangers = Dictionary(uniqueKeysWithValues: unnamed.map { teller in
            (teller, bySpot.values.filter { $0.contains { $0.who == teller } }.reduce(into: everybody) { $0.subtract($1.lazy.filter(\.isThere).map(\.who)) })
        })
        let unplaced = Set(project.outline[.unplaced].flatMap(\.all))
        var placed: [StoryScene] = [], loose: [StoryScene] = []
        for id in project.outline.all {
            guard let section = project.sections[id], !Pieces.outsideTheStory.contains(section.header.role) else { continue }
            let isLoose = unplaced.contains(id), language = project.language(of: id)
            for (number, part) in ([(nil, section.opening)] + section.scenes.map { (Optional($0.id), $0.blocks) }).enumerated() {
                let all = bySpot[.init(id, number)] ?? [], written = part.1.filter { $0.length > 0 }
                // A title page of a chapter, or a line above its first scene, is no scene.
                guard !written.isEmpty, number > 0 || section.scenes.isEmpty || !all.isEmpty else { continue }
                let scene = StoryScene(
                    scene: part.0, section: id, isLoose: isLoose, who: all.filter(\.isThere).map(\.who),
                    words: Dictionary(all.map { ($0.who, $0.words) }, uniquingKeysWith: { $0 + $1 }), sentence: Dictionary(all.map { ($0.who, $0.sentence) }, uniquingKeysWith: { first, _ in first }),
                    places: found.places[.init(id, number)] ?? [], perhaps: found.perhaps[.init(id, number)] ?? [],
                    mayTell: all.reduce(into: found.unclear.contains(.init(id, number)) ? tellers : []) { $0.formUnion(strangers[$1.who] ?? []) },
                    isUnread: written.allSatisfy { facts.report.unknownLanguages.contains($0.header.language ?? language) },
                    goesBack: written.first { ![.heading, .sceneHeading].contains($0.kind) }.flatMap { first in Self.goesBack(times[first.id] ?? []) }
                )
                if isLoose { loose.append(scene) } else { placed.append(scene) }
            }
        }
        return placed + loose
    }

    /// Only where a scene begins with it, and the words say how far: "Nine years earlier". Everything else isn't sure enough to say.
    private static func goesBack(_ times: [TimeExpression]) -> Passage? {
        times.first { time in
            guard time.telling == .narrated, time.passage.range.lowerBound < 12, time.judgement.certainty != .question,
                  case .distance(let distance) = time.meaning else { return false }
            return !distance.isLater && distance.amount != nil
        }?.passage
    }
}
