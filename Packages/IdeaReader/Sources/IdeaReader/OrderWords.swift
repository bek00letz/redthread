/// Words that say when a scene happens. English and French only. In other languages scenes stay as they were told.
enum OrderWords {
    /// `earlier` is before the scene told just before it.
    enum When { case first, earlier, last, unclear }

    private static let phrases: [(When, [String])] = [
        // Doubt comes first: "I'm not sure whether that's before that".
        (.unclear, ["before or after", "not sure when", "not sure whether", "don t know when", "avant ou après", "sais pas quand"]),
        (.earlier, ["before that", "before this", "before all that", "before all this", "before any of", "avant ça", "avant cela", "avant tout ça"]),
        (.first, ["starts with", "opens with", "begins with", "first thing that happens", "the opening", "first scene", "commence par"]),
        (.last, ["ends with", "in the end", "at the end", "at the very end", "last scene", "last thing", "à la fin", "finit par", "finit avec"]),
    ].map { (when, texts) in (when, texts.map { Told.words(in: $0).map(\.plain).joined(separator: " ") }) }

    /// A scene that opens with one of these may be out of place, but they are not enough to move it.
    private static let hints: Set<String> = ["before", "earlier", "avant"]

    static func cue(in told: Told, _ pieces: Set<Int>) -> (when: When, words: Range<String.Index>)? {
        for (when, texts) in phrases {
            for text in texts {
                if let place = told.places(of: text, in: pieces).first { return (when, place) }
            }
        }
        let opening = told.words.filter { pieces.contains($0.piece) }.prefix(5)
        return opening.first { hints.contains($0.plain) }.map { (.unclear, $0.range) }
    }
}
