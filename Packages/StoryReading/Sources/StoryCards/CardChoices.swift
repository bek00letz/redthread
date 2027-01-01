import ProjectModel
import StoryMemory
import StoryReading

/// Whose card words of the page can go on, without that card being open: whoever the paragraph is about first, and then
/// everybody and everywhere else, in the order of the list.
public struct CardChoices: Hashable, Sendable {
    public struct Choice: Hashable, Sendable, Identifiable {
        public let id: ItemID
        public let name: String
        /// What the words can be said to be about them.
        public let kinds: [StoryCard.Choice]
    }

    public let likely: [Choice]
    public let others: [Choice]
    public var all: [Choice] { likely + others }
    /// What the button for them says, where a question may be about somebody else. If there is only one, it says who.
    public private(set) var title = ""

    /// Whoever else can be the answer to a question, besides those it names itself. Nil if there is nobody.
    public init?(besides question: CardQuestion, _ reading: BookReading, _ project: Project, follow: (Passage) -> FollowedPassage) {
        guard let quote = question.quotes.first, let words = quote.place.passage else { return nil }
        let all = CardChoices(for: words, in: quote.place.section, reading, project, follow: follow)
        let named = question.answers.compactMap { if case .one(let id) = $0.reply { id } else { nil } }
        func rest(_ some: [Choice]) -> [Choice] { some.filter { !named.contains($0.id) && question.question.canMean($0.id, in: reading) } }
        (likely, others) = (rest(all.likely), rest(all.others))
        guard let first = self.all.first else { return nil }
        let isPlace = self.all.allSatisfy { reading.entity($0.id)?.kind == .known(.place) }
        title = self.all.count > 1 ? (isPlace ? "Somewhere else…" : "Someone else…") : question.answers.contains { $0.title == "No" } ? "No, \(first.name)" : first.name
    }

    /// The paragraph names whom it is about, mostly more than once or before anybody else. If it says only "he", that is
    /// whoever was named last before it. It is only an order, so nothing depends on it being right.
    /// - Parameters:
    ///   - project: as it is now. The reading may be a little older.
    ///   - follow: where words of the reading are now.
    public init(for words: Passage, in section: SectionID, _ reading: BookReading, _ project: Project, follow: (Passage) -> FollowedPassage) {
        let blocks = project.sections[section]?.blocks.map(\.id) ?? [], home = blocks.firstIndex(of: words.block) ?? -1
        let known = reading.record.entities.filter { if case .known = $0.kind { true } else { false } }
        var here: [(entity: StoryEntity, count: Int, first: Int)] = [], before: (entity: StoryEntity, block: Int, start: Int)?
        for entity in known {
            let places = entity.mentions.filter { $0.section == section }.compactMap { follow($0.passage).passage }
            let inside = places.filter { $0.block == words.block }.map(\.range.lowerBound)
            if let first = inside.min() { here.append((entity, inside.count, first)) }
            guard entity.kind == .known(.person) else { continue }
            for place in places {
                guard let block = blocks.firstIndex(of: place.block), block < home, before.map({ ($0.block, $0.start) < (block, place.range.lowerBound) }) ?? true else { continue }
                before = (entity, block, place.range.lowerBound)
            }
        }
        here.sort { ($0.entity.kind == .known(.person) ? 0 : 1, -$0.count, $0.first) < ($1.entity.kind == .known(.person) ? 0 : 1, -$1.count, $1.first) }
        var near = here.map(\.entity)
        if near.first?.kind != .known(.person), let before { near.insert(before.entity, at: 0) }
        near = Array(near.prefix(4))
        func choice(_ entity: StoryEntity) -> Choice { Choice(id: entity.id, name: reading.title(entity), kinds: StoryCard.Choice.all(about: entity)) }
        let first = Set(near.map(\.id)), rest = reading.order.filter { !first.contains($0) }.compactMap { id in known.first { $0.id == id } }
        likely = near.map(choice)
        others = (rest.filter { $0.kind == .known(.person) } + rest.filter { $0.kind != .known(.person) }).map(choice)
    }
}
