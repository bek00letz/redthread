import AppKit
import PinboardPage
import ProjectModel
import StoryCards
import StoryFacts
import StoryMemory
import StoryReading

/// Everybody on the board, and what they are to each other: worked out from one reading, and nothing of its own.
struct PeopleCast {
    struct Person {
        let id: OnBoard
        let name: String
        let shortName: String?
        let look: SubjectLook
        /// What tells them from somebody else with the same name.
        let difference: String?
        /// Every chapter they appear in, or every scene.
        let parts: Set<Part>
        let isOpen: Bool
    }

    /// What a book is counted in. A film is one script, and an act of a play is long, so there it is the scenes.
    enum Part: Hashable { case chapter(SectionID), scene(Int) }

    /// Two people, with everything they are to each other. Two who are more than one thing have one line.
    struct Line {
        let one: OnBoard, two: OnBoard
        /// What decides where they stand and how the line goes.
        let relation: Relation
        /// Empty for somebody the book doesn't name.
        let ties: [Tie]
        /// The words that say so of somebody without a name.
        var quotes: [Passage] = []
        let label: String
        /// In a sentence, for VoiceOver and for the paper the line opens.
        let sentences: [String]
        var isOpenQuestion: Bool { ties.contains { one in ties.contains(where: one.contradicts) } }
        var link: PeopleLayout.Link { PeopleLayout.Link(one: one, two: two, relation: relation) }
    }

    /// Who appears most often first.
    private(set) var people: [Person] = []
    private(set) var lines: [Line] = []
    private var isScript = false

    /// "1 chapter", "4 scenes".
    func count(_ parts: Set<Part>) -> String {
        let word = isScript ? "scene" : "chapter"
        return parts.count == 1 ? "1 \(word)" : "\(parts.isEmpty ? "No" : "\(parts.count)") \(word)\(parts.isEmpty ? "" : "s")"
    }

    static var nobody: PeopleCast { PeopleCast() }
    private init() {}

    /// Whether there is anybody to show. Asked after every letter, so it stops at the first.
    static func hasSomebody(_ reading: BookReading?) -> Bool { reading?.record.entities.contains(where: isShown) ?? false }

    /// "Her father" of one chapter, whom only a model saw, is not known to be the one of the next. The rules keep one place for him.
    private static func isShown(_ entity: StoryEntity) -> Bool {
        entity.kind == .known(.person) && !(!entity.isNamed && entity.kindJudgement.reasons.contains(.impliedOnly))
    }

    init(_ reading: BookReading, in project: Project, chapter: (SectionID) -> String) {
        isScript = ProjectForm.named(project.form).isScript
        let order = Dictionary(reading.order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let shown = reading.record.entities.filter(Self.isShown).sorted {
            ($1.mentions.count, order[$0.id] ?? .max, $0.id.uuid.uuidString) < ($0.mentions.count, order[$1.id] ?? .max, $1.id.uuid.uuidString)
        }
        var firstNames: [ItemID: String] = [:]
        for entity in shown {
            let title = reading.title(entity), first = entity.names.first { $0.judgement.reasons.contains(.firstName) }?.text
            firstNames[entity.id] = first ?? title
            // Where the book says nothing yet that tells two of one name apart, the chapter they come in does, as on the cards.
            let from = reading.record.sharedName(of: entity.id) == nil ? nil : entity.mentions.first.map { "From \(chapter($0.section))" }
            people.append(Person(
                id: OnBoard(entity.id), name: title, shortName: first,
                look: SubjectLook(found: title, .item(entity.id), .person, in: project), difference: reading.difference(entity) ?? from,
                parts: Set(entity.mentions.map { isScript ? .scene($0.spot.scene) : .chapter($0.section) }), isOpen: !entity.isNamed
            ))
        }

        let known = Set(shown.map(\.id))
        var pairs: [Set<ItemID>: [Tie]] = [:], all: [Set<ItemID>] = []
        for tie in reading.ties where tie.both.count == 2 && tie.both.isSubset(of: known) {
            if pairs[tie.both] == nil { all.append(tie.both) }
            pairs[tie.both, default: []].append(tie)
        }
        let strongest: [Relation] = [.parent, .married, .engaged, .siblings, .family]
        for pair in all {
            let ties = pairs[pair]!, main = strongest.lazy.compactMap { one in ties.first { $0.relation == one } }.first ?? ties[0]
            lines.append(Line(
                one: OnBoard(main.one), two: OnBoard(main.two), relation: main.relation, ties: ties, label: reading.label(for: ties),
                sentences: ties.map { reading.sentence(for: $0, chapter: chapter) }
            ))
        }
        for place in reading.openPlaces where known.contains(place.owner) {
            let id = OnBoard(place.owner, place.word), name = "\(firstNames[place.owner]!)’s \(place.word)"
            people.append(Person(
                id: id, name: name, shortName: place.word.prefix(1).uppercased() + place.word.dropFirst(),
                look: SubjectLook(found: name, .item(place.owner), .person, in: project), difference: nil, parts: [], isOpen: true
            ))
            for owner in [place.owner] + place.others where known.contains(owner) {
                lines.append(Line(
                    one: place.isFirst ? id : OnBoard(owner), two: place.isFirst ? OnBoard(owner) : id, relation: place.relation, ties: [], quotes: place.quotes,
                    label: place.word, sentences: ["\(name) has no name yet"]
                ))
            }
        }
    }
}
