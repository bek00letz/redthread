import ProjectModel
import StoryReading

/// Something the author said about words or somebody no longer there, in a row of its own. It is never dropped in silence: they put it on
/// other words, or let it go.
public struct LostWords: Hashable, Sendable, Identifiable {
    public let answer: LostAnswer
    /// What is gone: the words, or the name.
    public let text: String
    /// What was said about them.
    public let line: String
    /// The place in the text where the words are, or an empty one where they were, if the paragraph is still there.
    public let place: Passage?
    public let section: SectionID?
    public var id: DecisionID { answer.id }

    /// - Parameter isOnCard: whom it is about is clear from where it stands.
    init(_ answer: LostAnswer, in reading: BookReading, isOnCard: Bool) {
        self.answer = answer
        if let line = CardWords.lost(answer) {
            (text, self.line, place, section) = (answer.name ?? "Somebody else", line, nil, nil)
            return
        }
        let index = answer.gone ?? 0, words = answer.words[index]
        section = reading.section(of: words)
        guard answer.gone != nil else {
            text = answer.name ?? "Somebody"
            place = words
            line = if case .fact(let kind, let conclusion) = answer.meaning { "You said \(CardWords.quoted(conclusion?.text ?? words.quote.string)) · \(CardWords.title(kind))" } else { "" }
            return
        }
        let other = answer.words.indices.first { $0 != index }.map { CardWords.quoted(answer.words[$0].quote.string) }
        text = words.quote.string
        place = reading.project.passage(in: words.block, words.range.lowerBound..<words.range.lowerBound)
        line = switch answer.meaning {
        case .fact(let kind, let conclusion):
            "You said \(conclusion.map { "this means \(CardWords.quoted($0.text))" } ?? "so")\(isOnCard ? "" : answer.name.map { " about \($0)" } ?? "") · \(CardWords.title(kind))"
        case .mention: answer.name.map { "You said this means \($0)" } ?? "You said who this is"
        case .anchor: "You said the story hangs on this date"
        case .realHistory: "You said this really happened then"
        case .countedFrom:
            index == 0 ? "You said this counts from \(other ?? "other words")" : "You said \(other ?? "something") counts from this"
        case .sameTime: "You said this is the same time as \(other ?? "other words")"
        case .teller, .otherTeller: ""
        }
    }
}
