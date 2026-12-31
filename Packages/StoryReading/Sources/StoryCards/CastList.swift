import ProjectModel
import StoryMemory
import StoryReading

/// The list of everybody and everywhere the reading found: people, places, and names of which nobody knows yet.
public struct CastList: Hashable, Sendable {
    public struct Entry: Hashable, Sendable, Identifiable {
        public let id: ItemID
        public let name: String
        /// "First in Chapter 1 · The crossing"
        public let line: String
        public let kind: FoundKind
    }

    public enum Row: Hashable, Sendable, Identifiable {
        case heading(FoundKind)
        case entry(Entry)
        case remark(String)

        public enum ID: Hashable, Sendable { case heading(FoundKind), entry(ItemID), remark(String) }
        public var id: ID {
            switch self {
            case .heading(let kind): .heading(kind)
            case .entry(let entry): .entry(entry.id)
            case .remark(let words): .remark(words)
            }
        }
        /// The heading of a group.
        public var heading: String? { if case .heading(let kind) = self { CardWords.heading(kind) } else { nil } }
        public var entry: Entry? { if case .entry(let entry) = self { entry } else { nil } }
    }

    /// In the order that stays from one reading to the next.
    public let rows: [Row]

    /// - Parameter chapter: what a section is called in the sidebar.
    public init(_ reading: BookReading?, _ words: ReadingWords, chapter: (SectionID) -> String) {
        let remarks = words.remarks.map(Row.remark)
        guard let reading else {
            rows = remarks
            return
        }
        let known = Dictionary(uniqueKeysWithValues: reading.record.entities.map { ($0.id, $0) })
        let all = reading.order.compactMap { known[$0] }
        rows = [FoundKind.known(.person), .known(.place), .unknown].flatMap { kind -> [Row] in
            let entries = all.filter { $0.kind == kind }.map { entity in
                Entry(
                    id: entity.id, name: entity.title, line: entity.mentions.first.map { "First in \(chapter($0.section))" } ?? "Not in the text yet",
                    kind: kind
                )
            }
            return entries.isEmpty ? [] : [.heading(kind)] + entries.map(Row.entry)
        } + remarks
    }
}

extension StoryEntity {
    /// The name on a line of its own: "Ilse", "The captain".
    var title: String { isNamed ? label : label.prefix(1).uppercased() + label.dropFirst() }
    /// The same inside a sentence. Words that are no name are the author's, so they are quoted.
    var called: String { isNamed ? label : CardWords.quoted(label) }
}
