import ProjectModel
import ProjectSession
import StoryFacts
import StoryMemory
import StoryReading

extension BookReading {
    /// The name on a line of its own. Words from the text that tell somebody apart begin with a capital here: "Old Tom".
    public func title(_ entity: StoryEntity) -> String {
        entity.isNamed && record.sharedName(of: entity.id) == nil ? entity.label : entity.label.prefix(1).uppercased() + entity.label.dropFirst()
    }

    /// The same inside a sentence. Somebody whom only the name would name is told apart by what the book says: "Tom, “red hair”".
    /// Where the book says nothing yet, by the chapter: "Tom, from Chapter 3".
    public func called(_ entity: StoryEntity, _ chapter: (SectionID) -> String) -> String {
        guard entity.isNamed else { return CardWords.quoted(entity.label) }
        guard !isAlone(entity), let told = difference(entity) ?? entity.mentions.first.map({ "from \(chapter($0.section))" }) else { return entity.label }
        return "\(entity.label), \(told)"
    }

    /// The same as an answer to choose, where the others stand beside it.
    func choice(_ entity: StoryEntity, _ chapter: (SectionID) -> String) -> String { isAlone(entity) ? title(entity) : called(entity, chapter) }

    /// The sentence somebody comes in with.
    fileprivate func opening(_ passage: Passage) -> String? {
        sentence(around: passage, lead: 12).map { found in
            let words = (found.before + found.words + found.after).trimmingCharacters(in: .whitespaces), short = words.prefix(32)
            return CardWords.quoted(short.count == words.count ? words : short.prefix(upTo: short.lastIndex(of: " ") ?? short.endIndex) + "…")
        }
    }

    fileprivate func isAlone(_ entity: StoryEntity) -> Bool {
        guard let shared = record.sharedName(of: entity.id) else { return true }
        return shared.all.compactMap(record.entity).count { $0.label == entity.label } == 1
    }

    /// What tells one of several with the same name from the others, in the words of the book. Nil if there is nothing yet, or no need.
    public func difference(_ entity: StoryEntity) -> String? {
        guard let shared = record.sharedName(of: entity.id) else { return nil }
        if shared.rest == entity.id { return CardWords.unclear }
        if let words = shared.introductions[entity.id] { return CardWords.quoted(words.quote.string) }
        guard !isAlone(entity) || entity.label == plainName(of: shared) else { return nil }
        // Not what the book says of the others too.
        let others = Set(shared.people.filter { $0 != entity.id }.flatMap { facts(about: $0) }.map(\.said))
        if let fact = facts(about: entity.id).first(where: { !others.contains($0.said) }) { return CardWords.quoted(fact.words.quote.string) }
        // Where they come in, unless that is another one's chapter too.
        guard let first = entity.mentions.first, shared.people.contains(where: { $0 != entity.id && self.entity($0)?.mentions.first?.section == first.section }) else { return nil }
        return opening(first.passage)
    }
}

extension Fact {
    fileprivate var said: String { words.quote.string.lowercased() }
}

/// The places where a name of several people stands, chapter by chapter, for the author to say whom each one means.
public struct NamesakeList: Hashable, Sendable {
    /// Whom a place or a chapter means.
    public enum Who: Hashable, Sendable {
        case one(Int), several(Int), unclear
    }

    public struct Chapter: Hashable, Sendable {
        public let title: String
        /// "12 places"
        public let line: String
        public let who: Who
        /// All of them, also those that aren't shown.
        public let places: [Int]
        public let isOpen: Bool
        /// The first place in it, to know the chapter by.
        public let section: SectionID
    }

    public struct Place: Hashable, Sendable {
        public let number: Int
        public let sentence: FoundSentence
        public let place: StoryCard.Place
        public let who: Who
        public let isSaid: Bool
    }

    public enum Row: Hashable, Sendable, Identifiable {
        case chapter(Chapter), place(Place)
        public enum ID: Hashable, Sendable { case chapter(SectionID), place(Int) }
        public var id: ID { switch self { case .chapter(let one): .chapter(one.section); case .place(let one): .place(one.number) } }
    }

    /// "Two people called Tom"
    public let title: String
    public let explanation: String
    /// What each of them is called here, as long as they are being told apart.
    public let names: [String]
    /// What to call one more, who is somebody new. They would be the next one after `names`.
    public let another: String
    public let rows: [Row]
    /// What stays unclear, or why it can't be kept yet. Empty if there is nothing to say.
    public let remark: String
    public let canKeep: Bool

    /// - Parameter turned: chapters the author opened or closed. The others are open if something in them isn't clear.
    public init(
        _ separation: Separation, in reading: BookReading, turned: Set<SectionID> = [], follow: (Passage) -> FollowedPassage, chapter: (SectionID) -> String
    ) {
        let isPlace = separation.kind == .known(.place)
        title = "\(CardWords.several(separation.count, isPlace: isPlace)) called \(separation.name)"
        explanation = "Say who is meant where. The places nearby follow."
        let names = CardWords.names(of: separation, reading, chapter)
        self.names = names
        another = names.count == 1 ? "The other \(separation.name)" : "Another \(separation.name)"
        func who(_ place: Int) -> Who { separation.person(at: place).map(Who.one) ?? .unclear }
        let numbers = Dictionary(grouping: separation.places.indices) { separation.places[$0].section }
        var seen: Set<SectionID> = []
        let sections = separation.places.map(\.section).filter { seen.insert($0).inserted }
        rows = sections.flatMap { section -> [Row] in
            let all = numbers[section]!, whos = Set(all.map(who))
            let together: Who = whos.count == 1 ? whos.first! : whos.contains(.unclear) && whos.count == 2 ? .unclear : .several(whos.subtracting([.unclear]).count)
            let isOpen = (whos.count > 1 || whos.contains(.unclear)) != turned.contains(section)
            let head = Chapter(title: chapter(section), line: all.count == 1 ? "1 place" : "\(all.count) places", who: together, places: all, isOpen: isOpen, section: section)
            return [.chapter(head)] + (isOpen ? all : []).compactMap { number in
                let passage = separation.places[number].passage, now = follow(passage)
                return reading.sentence(around: passage).map { sentence in
                    .place(Place(
                        number: number, sentence: sentence, place: .init(
                            passage: now.passage, section: now.section ?? section, chapter: chapter(section), isBeingReadAgain: now.isBeingReadAgain
                        ), who: who(number), isSaid: separation.isSaid(number)
                    ))
                }
            }
        }
        let unclear = separation.places.indices.count { separation.person(at: $0) == nil }
        canKeep = separation.isReady
        remark = Set(separation.places.indices.compactMap(separation.person)).count < 2
            ? "First say where \(separation.count == 2 ? "the other" : "another") \(separation.name) is meant."
            : unclear > 0 ? "\(unclear == 1 ? "1 place stays" : "\(unclear) places stay") unclear. What the book says there goes on \(separation.count == 2 ? "neither" : "no") card." : ""
    }
}

extension CardWords {
    static let unclear = "Not clear which one"

    /// "Old Tom" where the book says so. Otherwise the one who had the card keeps the name, and the other one is the other.
    static func names(of separation: Separation, _ reading: BookReading, _ chapter: (SectionID) -> String) -> [String] {
        let found = separation.people.map { person -> String? in
            if let entity = person.id.flatMap(reading.record.entity), !separation.isNew {
                guard !reading.isAlone(entity), reading.difference(entity) == nil, let first = entity.mentions.first else { return reading.choice(entity, chapter) }
                return "From \(chapter(first.section))"
            }
            return person.byname.map { $0.prefix(1).uppercased() + $0.dropFirst() }
        }
        let origins = separation.people.map { $0.origin.map { separation.places[$0] } }
        return found.enumerated().map { index, name in
            if let name, found.count(where: { $0 == name }) == 1 { return name }
            if index == 0 { return separation.name }
            // Of more than two, each by where they come in.
            guard found.count > 2, let origin = origins[index] else { return "The other \(separation.name)" }
            let isAlone = origins.count { $0?.section == origin.section } == 1
            // The name is in the heading, and there is little room beside a chapter.
            return isAlone ? "From \(chapter(origin.section))" : reading.opening(origin.passage) ?? "Another \(separation.name)"
        }
    }
}
