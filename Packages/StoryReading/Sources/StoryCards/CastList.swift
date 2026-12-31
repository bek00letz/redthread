import ProjectModel
import StoryMemory
import StoryReading

/// The list of everybody and everywhere the reading found: people, places, and names of which nobody knows yet.
public struct CastList: Hashable, Sendable {
    public struct Entry: Hashable, Sendable, Identifiable {
        public let id: ItemID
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

        public enum ID: Hashable, Sendable { case heading(String), entry(ItemID), remark(String), lost(DecisionID) }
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
            let entries = all.filter { $0.kind == kind }.map { entity in
                let place = entity.mentions.first.map { "First in \(chapter($0.section))" } ?? "Not in the text yet"
                return Entry(id: entity.id, name: reading.title(entity), line: [reading.difference(entity), place].compactMap(\.self).joined(separator: " · "), kind: kind)
            }
            return entries.isEmpty ? [] : [.heading(CardWords.heading(kind))] + entries.map(Row.entry)
        } + gone + remarks
    }
}
