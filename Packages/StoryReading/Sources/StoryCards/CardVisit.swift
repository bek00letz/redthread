import StoryReading

/// What a card may ask while it is open: one question. When that is answered or dismissed, its place stays empty, so nothing
/// new arrives under the pointer. Whoever leaves without an answer finds it there the next time.
public struct CardVisit: Hashable, Sendable {
    /// Also once it is answered, because an undo brings it back.
    private var asked: BookQuestion.ID?
    private var mayAsk = false

    public init() {}

    /// The author opened the card.
    public mutating func open() { (asked, mayAsk) = (nil, true) }
    /// They came back to a card that is open. It had nothing to ask, and may have by now.
    public mutating func comeBack() { mayAsk = asked == nil }

    /// - Parameter questions: all that are open about whoever the card is of.
    /// - Returns: those that the card may show now.
    public func questions(of questions: [BookQuestion]) -> [BookQuestion] {
        asked.map { asked in questions.filter { $0.id == asked } } ?? (mayAsk ? questions : [])
    }

    public mutating func show(_ card: StoryCard) {
        asked = asked ?? card.question?.id
        mayAsk = false
    }
}
