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
    /// "Not now" and "Not this one".
    public let puttingOff: [Answer]
    public var id: BookQuestion.ID { question.id }

    /// - Parameter entity: whose card it is on, as the same question reads differently on another.
    /// - Returns: nil for a question that belongs on no card, or whose words were just changed.
    init?(
        _ question: BookQuestion, on entity: StoryEntity, in reading: BookReading, follow: (Passage) -> FollowedPassage, chapter: (SectionID) -> String
    ) {
        func name(_ id: ItemID) -> String { reading.entity(id)?.called ?? "" }
        let yesOrNo = [Answer(title: "Yes", reply: .yes), Answer(title: "No", reply: .no)]
        /// More than two of the same name say nothing new.
        var passages = Array(question.passages.prefix(2))
        switch question.subject {
        case .who(let asked):
            switch asked.subject {
            case .same(let one, let two):
                let isPlace = [one, two].contains { reading.entity($0)?.kind == .known(.place) }
                words = "Are \(name(one)) and \(name(two)) the same \(isPlace ? "place" : "person")?"
                answers = yesOrNo
            case .which(let one, let options):
                words = "Who is meant by \(CardWords.quoted(reading.entity(one)?.label ?? ""))?"
                answers = options.map { Answer(title: reading.entity($0)?.title ?? "", reply: .one($0)) } + [Answer(title: "None of them", reply: .no)]
            case .kind(let one):
                words = "Is \(name(one)) a person or a place?"
                answers = [
                    Answer(title: "Person", reply: .kind(.person)), Answer(title: "Place", reply: .kind(.place)), Answer(title: "Neither", reply: .notAName),
                ]
            case .shared(let one):
                words = "Is \(name(one)) the same one everywhere?"
                answers = [Answer(title: "Yes", reply: .onlyOne)]
            case .inside(let inner, let outer):
                words = "Is \(name(inner)) inside \(name(outer))?"
                answers = yesOrNo
            }
        case .whose(let fact):
            // The words in their sentence. The sentence itself is the second passage.
            passages = [fact.words]
            words = "Is this about \(entity.called)?"
            answers = [Answer(title: "Yes", reply: .one(entity.id)), Answer(title: "No", reply: .notOne(entity.id))]
        case .twoFacts:
            words = "These two don’t seem to match. If one is wrong, click it to change it."
            answers = [Answer(title: "Both are right", reply: .bothRight)]
        case .dates(let mismatch) where mismatch.reason == .age:
            words = "These ages don’t seem to match. If one is wrong, click it to change it."
            answers = [Answer(title: passages.count == 1 ? "It’s right" : "Both are right", reply: .bothRight)]
        // These are about when something happens, not about one person or place.
        case .dates, .countedFrom: return nil
        }
        self.question = question
        quotes = passages.compactMap { passage in
            let now = follow(passage)
            guard now.passage != nil, let section = now.section, let sentence = reading.sentence(around: passage) else { return nil }
            return Quote(sentence: sentence, place: .init(
                passage: now.passage, section: section, chapter: chapter(section), isBeingReadAgain: now.isBeingReadAgain
            ))
        }
        if quotes.isEmpty, !passages.isEmpty { return nil }
        puttingOff = [Answer(title: "Not now", reply: .later), Answer(title: "Not this one", reply: .notThisOne)]
    }
}
