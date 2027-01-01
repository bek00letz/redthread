import ProjectModel
import StoryReading
import StoryTime

/// "Told by" for chapters of the sidebar: who tells them as far as anybody knows, and whom the author can choose.
public struct TellerChoices: Hashable, Sendable {
    public struct Choice: Hashable, Sendable, Identifiable {
        public let id: ItemID
        public let name: String
        /// Nil if the author said it only of some of the chapters.
        public let isChosen: Bool?
    }

    /// The chapters it is about, also those in a part.
    public let sections: [SectionID]
    /// Who it seems to be, or that the author said it.
    public let line: String
    /// Whom the author chose and whoever is likeliest. Everybody else is one step further.
    public let people: [Choice]
    /// Everybody in the book, for a list that can be searched.
    public let everybody: [CastList.Entry]
    /// The author said nothing of any of them.
    public let isWorkedOut: Bool

    /// More than these are no help in a menu.
    static let few = 8

    /// The chapters these rows of the sidebar stand for. Nil if nobody tells one of them by "I", such as a dedication, or if they
    /// belong to different stories.
    public static func sections(_ rows: [SectionID], of project: Project) -> [SectionID]? {
        let sections = BookReading.chapters(in: rows, of: project)
        guard let first = sections.first, rows.allSatisfy({ !BookReading.chapters(in: [$0], of: project).isEmpty }),
              sections.allSatisfy({ project.world(of: $0) == project.world(of: first) }) else { return nil }
        return sections
    }

    /// - Parameter rows: the sections chosen in the sidebar.
    /// - Returns: nil where `sections` is.
    public init?(_ rows: [SectionID], in reading: BookReading, _ project: Project, chapter: (SectionID) -> String) {
        guard let sections = Self.sections(rows, of: project), let first = sections.first else { return nil }
        let tellers = sections.map(reading.narration.teller), said = tellers.filter(\.isSaid).compactMap { $0.who?.item }
        self.sections = sections
        isWorkedOut = !tellers.contains { $0.isSaid || $0.isApart }
        let all = reading.mayTell(first), chosen = said.reduce(into: [ItemID]()) { if !$0.contains($1) { $0.append($1) } }
        // Whoever tells the first is not among those who may be somebody else.
        let now = tellers[0].who?.item.map { [$0] } ?? [], order = chosen + (now + all).filter { !chosen.contains($0) }
        people = order.prefix(max(Self.few, chosen.count)).compactMap { id in
            guard let entity = reading.entity(id) else { return nil }
            let count = said.count { $0 == id }
            return Choice(id: id, name: reading.title(entity), isChosen: count == 0 ? false : count == sections.count ? true : nil)
        }
        everybody = order.compactMap(reading.entity).map { CastList.Entry($0, in: reading, chapter: chapter) }
        line = if Set(tellers).count > 1 { Set(tellers.map(\.who)).count > 1 ? "Different people tell these" : "You said it of some of these" } else if tellers[0].isSaid {
            "You said who tells \(sections.count == 1 ? "it" : "them")"
        } else if tellers[0].isApart {
            "You said it’s somebody else"
        } else if let who = tellers[0].who {
            who.item.flatMap(reading.entity).map { "It seems to be \(reading.title($0))" } ?? "Somebody tells it who has no name yet"
        } else {
            tellers[0].isUnclear ? "It isn’t clear who tells it" : "Nobody says “I” here so far"
        }
    }
}
