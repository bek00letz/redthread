import IdeaReader

extension IdeaReading {
    /// The place of one of the new cards in `known`.
    public func index(_ subject: Subject) -> Int {
        switch subject {
        case .person(let index): index
        case .place(let index): people.count + index
        }
    }

    /// The whole reading in plain text, for the trial and its write-up.
    public var summary: String {
        var lines: [String] = []
        func words(_ pieces: Set<Int>) -> String { told.passages(pieces).map { "“\($0)”" }.joined(separator: " ") }
        for (name, cards) in [("Person", people), ("Place", places)] {
            for card in cards {
                lines.append("\(name): \(title(card))\n    \(words(card.named))" + (card.thought.isEmpty ? "" : "\n    perhaps also \(words(card.thought))"))
            }
        }
        for (index, scene) in scenes.enumerated() {
            let order = switch scene.order {
            case .said(let clue): "said: “\(told.said(clue))”"
            case .asTold: "as told"
            case .unsure: "unsure"
            }
            lines.append("Scene \(index + 1): \(title(scene)) [\(order)]\(scene.hasOpeningWordsAsTitle ? " [opening words]" : "")\n    \(words(scene.pieces))")
        }
        for chapter in chapters { lines.append("Chapter: scenes \(chapter.lowerBound + 1) to \(chapter.upperBound)") }
        for gap in gaps { lines.append("Gap: \(gap.kind) in “\(told.said(gap.piece))”") }
        for double in doubles { lines.append("Question: is \(known[index(double.one)].title) the same as \(known[index(double.other)].title)?") }
        for part in unread { lines.append("Not read: pieces \(part.pieces.lowerBound + 1) to \(part.pieces.upperBound), \(part.problem.rawValue)") }
        lines.append("Left over: \(words(Set(leftOver)))")
        return lines.joined(separator: "\n")
    }
}
