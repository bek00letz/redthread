import ProjectModel
import StoryReading

/// Something the author said about words that are gone, in a row of its own. It is never dropped in silence: they put it on
/// other words, or let it go.
public struct LostWords: Hashable, Sendable, Identifiable {
    public let answer: LostAnswer
    /// The words that are gone.
    public let text: String
    /// What was said about them.
    public let line: String
    /// The place in the text where they were, if the paragraph is still there. There are no words in it.
    public let place: Passage?
    public let section: SectionID?
    public var id: DecisionID { answer.id }

    /// - Parameter isOnCard: whom it is about is clear from where it stands.
    init(_ answer: LostAnswer, in reading: BookReading, isOnCard: Bool) {
        let gone = answer.words[answer.gone], other = answer.words.indices.first { $0 != answer.gone }.map { CardWords.quoted(answer.words[$0].quote.string) }
        self.answer = answer
        text = gone.quote.string
        place = reading.project.passage(in: gone.block, gone.range.lowerBound..<gone.range.lowerBound)
        section = reading.section(of: gone)
        line = switch answer.meaning {
        case .fact(let kind):
            "You said so\(isOnCard ? "" : answer.name.map { " about \($0)" } ?? "") · \(CardWords.title(kind))"
        case .mention: answer.name.map { "You said this means \($0)" } ?? "You said who this is"
        case .anchor: "You said the story hangs on this date"
        case .realHistory: "You said this really happened then"
        case .countedFrom:
            answer.gone == 0 ? "You said this counts from \(other ?? "other words")" : "You said \(other ?? "something") counts from this"
        case .sameTime: "You said this is the same time as \(other ?? "other words")"
        }
    }
}
