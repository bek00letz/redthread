import Foundation
import ProjectModel
import ProjectSession

/// The sentence a question comes from, as it is shown below it. A hole is an empty gap in it, because its words are the
/// question already.
struct QuotedSentence: Equatable {
    enum Piece: Equatable {
        case words(String)
        /// Whom the question is about.
        case raised(String)
        case gap
    }

    let pieces: [Piece]

    /// For someone who can't see it.
    var spoken: String {
        pieces.map { piece in
            switch piece {
            case .words(let words), .raised(let words): words
            case .gap: "a hole"
            }
        }.joined()
    }

    /// Nil when there is nothing to read in it. A sentence that is nothing but the hole gives way to the one before it.
    init?(for question: OwnQuestion, in project: Project) {
        guard let section = project.sections[question.section], let text = Self.text(of: question.raisedBy.block, in: section) else { return nil }
        let range = text.moved(question.raisedBy.range), found = FoundSentence(around: range, in: ExactString(text.words))
        if Self.says(found.before + found.after) {
            let isHole = found.words == Self.gap
            pieces = Self.pieces(found.before) + (isHole ? [.gap] : [.raised(found.words)]) + Self.pieces(found.after)
            return
        }
        guard found.words == Self.gap, let before = Self.sentence(before: range.lowerBound, found.before, text.words, question.raisedBy.block, in: section) else { return nil }
        pieces = Self.pieces(before)
    }

    // MARK: Holes as one sign each

    /// Nobody writes this one. So a question mark in a hole doesn't end the sentence around it either.
    private static let gap = "\u{E000}"

    /// - Returns: also where a range of the paragraph is in these words.
    private static func text(of block: BlockID, in section: ProjectSection) -> (words: String, moved: (Range<Int>) -> Range<Int>)? {
        guard let whole = section.passage(in: block, 0..<Int.max) else { return nil }
        let holes = section.holes.filter { $0.block == block }.map(\.range), words = NSMutableString(string: whole.quote.string)
        for hole in holes.reversed() { words.replaceCharacters(in: NSRange(hole), with: gap) }
        func moved(_ place: Int) -> Int {
            holes.reduce(place) { now, hole in hole.upperBound <= place ? now - hole.count + 1 : hole.lowerBound < place ? now - (place - hole.lowerBound) + 1 : now }
        }
        return (words as String, { moved($0.lowerBound)..<max(moved($0.upperBound), moved($0.lowerBound)) })
    }

    private static func says(_ words: String) -> Bool { words.contains { $0.isLetter || $0.isNumber } }

    /// The one before, in this paragraph or at the end of the last one in the same scene.
    private static func sentence(before place: Int, _ lead: String, _ words: String, _ block: BlockID, in section: ProjectSection) -> String? {
        var before = (words as NSString).substring(to: place)
        if before.hasSuffix(lead) { before.removeLast(lead.count) }
        if !before.contains(where: { !$0.isWhitespace }) {
            let blocks = ([section.opening] + section.scenes.map(\.blocks)).first { $0.contains { $0.id == block } } ?? []
            guard let index = blocks.firstIndex(where: { $0.id == block }), index > 0 else { return nil }
            before = text(of: blocks[index - 1].id, in: section)?.words ?? ""
        }
        while before.last?.isWhitespace == true { before.removeLast() }
        let end = before.utf16.count
        guard end > 0 else { return nil }
        let found = FoundSentence(around: end - 1..<end, in: ExactString(before)), all = found.before + found.words + found.after
        return says(all) ? all : nil
    }

    private static func pieces(_ words: String) -> [Piece] {
        var result: [Piece] = []
        for (index, part) in words.components(separatedBy: gap).enumerated() {
            if index > 0 { result.append(.gap) }
            if !part.isEmpty { result.append(.words(part)) }
        }
        return result
    }
}
