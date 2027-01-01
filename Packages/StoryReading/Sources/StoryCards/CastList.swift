import ProjectModel
import StoryMemory
import StoryReading
import StoryTime

/// The list of everybody and everywhere the reading found: people, places, and names of which nobody knows yet.
public struct CastList: Hashable, Sendable {
    public struct Entry: Hashable, Sendable, Identifiable {
        public let id: Who
        /// Nil for a narrator nobody knows.
        public var item: ItemID? { id.item }
        public let name: String
        /// "First in Chapter 1 · The crossing", and before it what tells somebody from another with the same name.
        public let line: String
        public let kind: FoundKind
    }

    public enum Row: Hashable, Sendable, Identifiable {
        case heading(String)
        case entry(Entry)
        case remark(String)
        /// What the author said about words that are gone, and that belongs on no card.
        case lost(LostWords)

        public enum ID: Hashable, Sendable { case heading(String), entry(Who), remark(String), lost(DecisionID) }
        public var id: ID {
            switch self {
            case .heading(let title): .heading(title)
            case .entry(let entry): .entry(entry.id)
            case .remark(let words): .remark(words)
            case .lost(let words): .lost(words.id)
            }
        }
        /// The heading of a group.
        public var heading: String? { if case .heading(let title) = self { title } else { nil } }
        public var entry: Entry? { if case .entry(let entry) = self { entry } else { nil } }
    }

    /// In the order that stays from one reading to the next.
    public let rows: [Row]

    /// - Parameters:
    ///   - lost: what the author said about words that are gone. Here is what has no card: dates, and whoever went with them.
    ///   - chapter: what a section is called in the sidebar.
    public init(_ reading: BookReading?, _ words: ReadingWords, lost: [LostAnswer] = [], chapter: (SectionID) -> String) {
        let remarks = words.remarks.map(Row.remark)
        guard let reading else {
            rows = remarks
            return
        }
        let known = Dictionary(uniqueKeysWithValues: reading.record.entities.map { ($0.id, $0) })
        let all = reading.order.compactMap { known[$0] }
        let homeless = lost.filter { $0.about == nil }
        let gone = [(CardWords.gone, homeless.filter { $0.gone != nil }), (CardWords.nobody, homeless.filter { $0.gone == nil })].flatMap { title, lost in
            lost.isEmpty ? [] : [Row.heading(title)] + lost.map { .lost(LostWords($0, in: reading, isOnCard: false)) }
        }
        rows = [FoundKind.known(.person), .known(.place), .unknown].flatMap { kind -> [Row] in
            // Whoever tells the book and has no name yet comes before those who have one.
            let unknown = kind == .known(.person) ? reading.narration.tellers.filter { $0.who.item == nil } : []
            let entries = unknown.map { Entry(id: $0.who, name: CardWords.narrator, line: CardWords.tells($0.sections, in: reading, chapter) ?? "", kind: kind) }
                + all.filter { $0.kind == kind }.map { Entry($0, in: reading, chapter: chapter) }
            return entries.isEmpty ? [] : [.heading(CardWords.heading(kind))] + entries.map(Row.entry)
        } + gone + remarks
    }
}

extension CastList.Entry {
    init(_ entity: StoryEntity, in reading: BookReading, chapter: (SectionID) -> String) {
        let place = entity.mentions.first.map { "First in \(chapter($0.section))" } ?? "Not in the text yet"
        let tells = reading.told(by: .item(entity.id)).isEmpty ? nil : "Narrator"
        self.init(id: .item(entity.id), name: reading.title(entity), line: [reading.difference(entity), tells, place].compactMap(\.self).joined(separator: " · "), kind: entity.kind)
    }

    /// What dropping somebody here does, in the words of whoever it is dropped on.
    public func taking(_ other: Self) -> String {
        if item == nil || other.item == nil { return "Is the narrator" }
        return name == other.name ? "Makes the two one" : "Will also be called \(other.name)"
    }
}

extension BookReading {
    /// "This is the same person as…", if there is anybody else it could be.
    public func sameAsTitle(_ id: ItemID) -> String? {
        guard let entity = entity(id), order.contains(where: { canBeOne(entity.id, $0) }) else { return nil }
        return CardWords.sameAs(entity.kind)
    }

    /// Who may be whoever tells this section, the likeliest first.
    public func mayTell(_ section: SectionID, chapter: (SectionID) -> String) -> [CastList.Entry] {
        mayTell(section).compactMap(entity).map { CastList.Entry($0, in: self, chapter: chapter) }
    }

    /// The section to say it of when the author says who somebody is that tells the book: the first they tell. It can always be somebody
    /// new, whom the book doesn't name.
    public func sectionToName(_ who: Who) -> SectionID? {
        told(by: who).first.flatMap { narration.begins($0, current(who)) ? $0 : nil }
    }

    /// Whether one of these tells the book and has no name yet, and the other may be them.
    /// - Returns: what to keep: who it is, and the section they tell first.
    public func teller(_ one: Who, _ other: Who) -> (who: ItemID, section: SectionID)? {
        guard (one.item == nil) != (other.item == nil), let id = one.item ?? other.item,
              let first = sectionToName(one.item == nil ? one : other), mayTell(first).contains(id) else { return nil }
        return (id, first)
    }

    /// Whom somebody can be said to be the same as, the likeliest first.
    public func sameAs(_ id: ItemID, chapter: (SectionID) -> String) -> [CastList.Entry] {
        others(for: id).compactMap(entity).map { CastList.Entry($0, in: self, chapter: chapter) }
    }
}
