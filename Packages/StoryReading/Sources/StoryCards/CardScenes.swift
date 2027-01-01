import ProjectModel
import StoryReading
import StoryTime

/// The scenes on a card: the words of the book that say what somebody does there, and quietly below them where that is and who is with them.
extension StoryCard {
    public struct Scene: Hashable, Sendable {
        public let id: String
        /// A whole sentence of the book.
        public let text: String
        /// "Chapter 3 · Low tide · Larkhouse · with Tobin"
        public let line: String
        public let place: Place
    }

    /// Three are enough to go on from.
    static let fewScenes = 3

    /// - Parameter showsAll: the author asked for all of them.
    /// - Returns: nothing for somebody in one scene only. Where that is, the card says already.
    static func scenes(
        of who: Who, in reading: BookReading, at point: SectionID?, showsAll: Bool, place: (Passage, SectionID) -> Place
    ) -> (rows: [Row], all: [Scene]) {
        let stops = reading.follow(who).stops
        guard stops.count > 1 else { return ([], []) }
        let isPlace = who.item.flatMap(reading.entity)?.kind == .known(.place)
        let all = stops.map { stop in
            let there = place(stop.words, stop.scene.section)
            let title = stop.scene.scene.flatMap { id in reading.project.sections[stop.scene.section]?.scenes.first { $0.id == id } }?.title.string ?? ""
            let others = CardWords.some(stop.others.map { $0.item.flatMap(reading.entity).map(reading.title) ?? CardWords.narrator.lowercased() })
            let parts = [there.chapter, title, stop.place.flatMap(reading.entity).map(reading.title) ?? "", others.isEmpty ? "" : isPlace ? others : "with \(others)"]
            return Scene(id: stop.id, text: stop.words.quote.string.split(whereSeparator: \.isNewline).joined(separator: " "), line: parts.filter { !$0.isEmpty }.joined(separator: " · "), place: there)
        }
        let shown = showsAll ? stops.indices : latest(of: stops, at: point, in: StoryOrder(reading.project.outline))
        var rows = shown.flatMap { index -> [Row] in
            let isLast = index == stops.indices.last || stops[index + 1].scene.isLoose
            return [.scene(all[index])] + (stops[index].away == 0 ? [] : [.away(CardWords.away(stops[index].away, isLast: isLast), after: all[index].id)])
        }
        if stops.count > fewScenes { rows.append(.allScenes(stops.count, areShown: showsAll)) }
        return (rows, all)
    }

    /// The last few up to where the author is working, because that is what they go on from. Before the first one, the first few.
    private static func latest(of stops: [ThroughTheBook.Stop], at point: SectionID?, in order: StoryOrder) -> Range<Int> {
        let placed = stops.prefix { !$0.scene.isLoose }
        guard !placed.isEmpty else { return stops.suffix(fewScenes).indices }
        let end = placed.lastIndex { !order.isAfter($0.scene.section, point) }.map { $0 + 1 } ?? 0
        return max(0, end - fewScenes)..<min(stops.count, max(end, fewScenes))
    }
}
