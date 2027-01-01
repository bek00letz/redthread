import ProjectModel
import StoryFacts
import StoryMemory
import StoryTime

/// Somebody followed through the book, scene by scene, or a place and whoever comes there.
///
/// It is made of `BookReading.scenes()` and nothing else, as the boards are, so the card and the boards can never say different things.
public struct ThroughTheBook: Sendable {
    /// One scene they are in. For a place, one in which somebody is there.
    public struct Stop: Sendable, Identifiable {
        public let scene: StoryScene
        /// The sentence of the book that says what they do there.
        public let words: Passage
        /// Who is there with them. For a place, who is there.
        public let others: [Who]
        /// Where they are, if the book says so of one place only.
        public let place: ItemID?
        /// For how many scenes nothing is said of them after this one. 0 unless that is long for this book.
        public let away: Int

        public var id: String { scene.id }
    }

    /// In the order of the book, and those without a place in it at the end.
    public let stops: [Stop]
}

extension StoryScene {
    /// From how many scenes on somebody is away for long: a fifth of the book, but never less than five nor more than ten.
    /// - Parameter count: how many scenes the book has.
    public static func long(_ count: Int) -> Int { min(10, max(5, (count + 4) / 5)) }
}

extension BookReading {
    public func follow(_ who: Who) -> ThroughTheBook {
        let who = current(who)
        if case .item(let id) = who, entity(id)?.kind == .known(.place) { return follow(place: id) }
        return follow { scene in
            guard scene.who.contains(who) else { return nil }
            return scene.sentence[who].map { ($0, scene.who.filter { $0 != who }, place(of: who, in: scene)) }
        } isWithout: { $0.isWithout(who) }
    }

    private func follow(place id: ItemID) -> ThroughTheBook {
        let inside = Set(record.containments.filter { current($0.outer) == id }.map { current($0.inner) }).union([id])
        return follow { scene in
            let there = scene.places.filter { inside.contains(current($0.place)) }
            guard let first = there.first else { return nil }
            // Only who is said to be there. A scene moves on, and who comes into it later may be somewhere else by then.
            let said = Set(there.compactMap(\.who))
            return (first.words, scene.who.filter(said.contains), nil)
        } isWithout: { scene in
            !scene.isUnread && !scene.places.contains { inside.contains(current($0.place)) }
        }
    }

    /// Nil where it isn't said, and where it may be one of several.
    private func place(of who: Who, in scene: StoryScene) -> ItemID? {
        let all = Set(scene.places.filter { $0.who == who }.map { current($0.place) })
        // "In the kitchen at Larkhouse" is in the kitchen.
        let inner = all.filter { one in !record.containments.contains { current($0.outer) == one && all.contains(current($0.inner)) } }
        return inner.count == 1 ? inner.first : nil
    }

    private func follow(
        _ stop: (StoryScene) -> (words: Passage, others: [Who], place: ItemID?)?, isWithout: (StoryScene) -> Bool
    ) -> ThroughTheBook {
        let scenes = scenes(), placed = scenes.prefix { !$0.isLoose }, long = StoryScene.long(placed.count)
        let found = scenes.enumerated().compactMap { number, scene in stop(scene).map { (number, scene, $0) } }
        return ThroughTheBook(stops: found.enumerated().map { index, one in
            let (number, scene, said) = one
            let next = index + 1 < found.count ? min(found[index + 1].0, placed.count) : placed.count
            // Where nobody can tell whether they are there, they may be.
            var away = 0, most = 0
            for between in scenes[min(number + 1, next)..<next] {
                away = isWithout(between) ? away + 1 : 0
                most = max(most, away)
            }
            return ThroughTheBook.Stop(scene: scene, words: said.words, others: said.others, place: said.place, away: most >= long ? most : 0)
        })
    }
}
