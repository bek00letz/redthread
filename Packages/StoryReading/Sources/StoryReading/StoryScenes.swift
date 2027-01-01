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
    /// Somebody is named who may be one of these. Nobody can say that they are away.
    public let perhaps: Set<ItemID>
    /// Whoever tells some of the book by "I" may be the "I" in this one. Nobody can say that they are away.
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

extension BookReading {
    /// Every scene that tells of something, as the book tells them, and those without a place in it at the end.
    public func scenes() -> [StoryScene] {
        let found = facts.appearances(record, narration), tellers = Set(narration.tellers.map(\.who)), bySpot = Dictionary(grouping: found.all) { Appearances.Spot($0.section, $0.scene) }
        let times = Dictionary(grouping: timeline.moments.compactMap(\.expression), by: \.passage.block)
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
                    words: Dictionary(all.map { ($0.who, $0.words) }, uniquingKeysWith: { $0 + $1 }), perhaps: found.perhaps[.init(id, number)] ?? [],
                    mayTell: found.unclear.contains(.init(id, number)) ? tellers : [],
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
