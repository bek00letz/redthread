import ProjectModel
import ProjectSession
import StoryFacts
import StoryMemory
import StoryReading

/// One question on a card, in words. It starts from the author's own sentence.
public struct CardQuestion: Hashable, Sendable, Identifiable {
    public struct Quote: Hashable, Sendable {
        public let sentence: FoundSentence
        public let place: StoryCard.Place
        /// "Concluded: short", if it is about that and not about the words themselves.
        public let concluded: String?
        /// The fact on the same card that the sentence is about. Whatever can be said about it is said there.
        public let row: StoryCard.Row.ID?
    }

    public struct Answer: Hashable, Sendable {
        public let title: String
        public let reply: Reply
    }

    /// What to hand back with the answer.
    public let question: BookQuestion
    public let words: String
    public let quotes: [Quote]
    public let answers: [Answer]
    /// Whatever the reason: it doesn't matter, it's about something else, or it was misread. To leave it for another day
    /// needs no answer, because it is there again when the card is opened the next time.
    public let dismissal = Answer(title: "Don’t ask this", reply: .notThisOne)
    /// Two sentences, of which one may have to be changed.
    public let asksToChange: Bool
    public var id: BookQuestion.ID { question.id }

    /// - Parameter entity: whose card it is on, as the same question reads differently on another.
    /// - Returns: nil for a question that belongs on no card, or whose words were just changed.
    init?(
        _ question: BookQuestion, on entity: StoryEntity, in reading: BookReading, follow: (Passage) -> FollowedPassage, chapter: (SectionID) -> String
    ) {
        func name(_ id: ItemID) -> String { reading.entity(id).map { reading.called($0, chapter) } ?? "" }
        let yesOrNo = [Answer(title: "Yes", reply: .yes), Answer(title: "No", reply: .no)]
        /// More than two of the same name say nothing new.
        var passages = Array(question.passages.prefix(2)), facts: [Fact] = [], asksToChange = false
        switch question.subject {
        case .who(let asked):
            switch asked.subject {
            case .same(let one, let two):
                let isPlace = [one, two].contains { reading.entity($0)?.kind == .known(.place) }
                words = "Are \(name(one)) and \(name(two)) the same \(isPlace ? "place" : "person")?"
                answers = yesOrNo
            case .which(let one, let options):
                words = "Who is meant by \(CardWords.quoted(reading.entity(one)?.label ?? ""))?"
                answers = options.map { Answer(title: reading.entity($0).map(reading.title) ?? "", reply: .one($0)) } + [Answer(title: "None of them", reply: .no)]
            case .kind(let one):
                words = "Is \(name(one)) a person or a place?"
                answers = [
                    Answer(title: "Person", reply: .kind(.person)), Answer(title: "Place", reply: .kind(.place)), Answer(title: "Neither", reply: .notAName),
                ]
            case .shared(let one, let count):
                let isPlace = reading.entity(one)?.kind == .known(.place)
                words = "Is \(name(one)) one \(isPlace ? "place" : "person") or \(CardWords.number(count))?"
                answers = [Answer(title: isPlace ? "One place" : "One person", reply: .onlyOne), Answer(title: "\(CardWords.several(count, isPlace: isPlace))…", reply: .several)]
            case .meant(_, let people):
                words = "Which \(question.passages.first?.quote.string ?? "") is this?"
                answers = people.compactMap(reading.entity).map { Answer(title: reading.choice($0, chapter), reply: .one($0.id)) }
            case .inside(let inner, let outer):
                words = "Is \(name(inner)) inside \(name(outer))?"
                answers = yesOrNo
            }
        case .whose(let fact):
            // The words in their sentence. The sentence itself is the second passage.
            passages = [fact.words]
            words = "Is this about \(reading.called(entity, chapter))?"
            answers = [Answer(title: "Yes", reply: .one(entity.id)), Answer(title: "No", reply: .notOne(entity.id))]
        case .family(let tie):
            // From this card: "Is Ada Holm Mr. Holm’s daughter?"
            let other = entity.id == tie.one ? tie.two : tie.one
            let relative = reading.facts.relative(other, of: entity.id, tie.relation, isParent: other == tie.one)
            words = "Is \(name(other)) \(CardWords.whose(name(entity.id))) \(relative.rawValue)?"
            answers = yesOrNo
        case .twoFacts(let pair):
            (facts, asksToChange) = ([pair.first, pair.second], true)
            words = "These two don’t seem to match. If one is wrong, click it to change it."
            answers = [Answer(title: "Both are right", reply: .bothRight)]
        case .dates(let mismatch) where mismatch.reason == .age:
            asksToChange = true
            let isOne = passages.count == 1
            words = isOne ? "This age doesn’t seem to match. If it’s wrong, click it to change it." : "These ages don’t seem to match. If one is wrong, click it to change it."
            answers = [Answer(title: isOne ? "It’s right" : "Both are right", reply: .bothRight)]
        // These are about when something happens, not about one person or place.
        case .dates, .countedFrom: return nil
        }
        self.question = question
        self.asksToChange = asksToChange
        quotes = passages.enumerated().compactMap { index, passage in
            let now = follow(passage)
            guard now.passage != nil, let section = now.section, let sentence = reading.sentence(around: passage) else { return nil }
            let fact = facts.isEmpty ? nil : reading.facts(about: entity.id).first { $0.id == facts[index].id || $0.conclusion == facts[index].conclusion && $0.alsoAt.contains(facts[index].words) }
            return Quote(sentence: sentence, place: .init(
                passage: now.passage, section: section, chapter: chapter(section), isBeingReadAgain: now.isBeingReadAgain
            ), concluded: facts.isEmpty ? nil : facts[index].conclusion.map { CardWords.concluded($0) }, row: fact.map { .fact($0.id) })
        }
        if quotes.isEmpty, !passages.isEmpty { return nil }
    }
}
