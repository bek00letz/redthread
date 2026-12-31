import ProjectModel
import ProjectSession

/// What can be done with the chosen rows. Buttons, the keyboard and VoiceOver all ask this, so there is one answer.
extension Arrangement {
    public enum Command: Hashable, Sendable, CaseIterable { case join, becomeChapter, leaveOut, putBack, useFirstLine }

    public struct Offer: Hashable, Sendable {
        public let command: Command
        public let title: String
        /// What it does, or why it can't be done now.
        public let help: String
        public let isEnabled: Bool
    }

    public func offers(for rows: [Row]) -> [Offer] {
        let rows = inOrder(rows)
        guard let first = rows.first else { return [] }
        if rows.allSatisfy(isLeftOut) {
            let canPutBack = canPutBack(rows)
            let isInside = if case .scene = first { true } else { false }
            let elsewhere = isInside ? "Put back what it is part of, or drag it to where it belongs" : "Drag it to where it belongs"
            return [Offer(
                command: .putBack, title: "Put back",
                help: canPutBack ? "Puts it where it was" : elsewhere, isEnabled: canPutBack
            )]
        }
        var offers: [Offer] = []
        let heading = "A scene heading always begins a scene. Make it another kind of line first"
        if rows.count > 1 {
            let canJoin = canJoin(rows)
            offers.append(Offer(
                command: .join, title: "Join into one",
                help: canJoin ? "They become one, in this order" : rows.dropFirst().contains(where: keepsItsBeginning) ? heading : "Only neighbors of the same kind can become one", isEnabled: canJoin
            ))
        } else {
            let isScene = if case .scene = first { true } else { false }
            let target = joinName(first)
            offers.append(Offer(
                command: .join, title: isScene ? "Join with scene above" : "Join with \(chapterName) above",
                help: target.map { "It goes on where \($0) ends" } ?? (keepsItsBeginning(first) ? heading : "There is nothing above it to join it with"), isEnabled: target != nil
            ))
            if isScene {
                let can = canBecomeChapter(first)
                offers.append(Offer(
                    command: .becomeChapter, title: "Make it a \(chapterName)",
                    help: can ? "A new \(chapterName) begins here" : "The \(chapterName) begins here already", isEnabled: can
                ))
            }
        }
        offers.append(Offer(
            command: .leaveOut, title: "Leave out",
            help: "Takes it out of the book, to Not placed. No words are lost, and you can put it back", isEnabled: canLeaveOut(rows)
        ))
        if rows.count == 1, let line = firstLine(of: first) {
            offers.append(Offer(command: .useFirstLine, title: "Use first line as title", help: "\(Quoted.name(line)) becomes the title", isEnabled: true))
        }
        return offers
    }

    /// - Returns: the row to show next, and what happened, for someone who can't see it.
    public func perform(_ command: Command, on rows: [Row]) throws -> (row: Row?, words: String) {
        let one = rows.count == 1 ? contents.item(rows[0])?.shortName : nil
        let name = one ?? "\(rows.count) rows"
        switch command {
        case .join:
            let target = rows.count == 1 ? joinName(rows[0]) : nil
            return (try join(rows), target.map { "\(name) joined with \($0)" } ?? "\(name) joined")
        case .becomeChapter: return (try becomeChapter(rows[0]), "\(name) is a \(chapterName) now")
        case .leaveOut: return (try leaveOut(rows), "\(name) left out")
        case .putBack: return (try putBack(rows), "\(name) put back")
        case .useFirstLine:
            try useFirstLine(of: rows[0])
            return (rows[0], "\(contents.item(rows[0])?.shortName ?? name) is the title now")
        }
    }
}
