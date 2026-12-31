import Foundation
import ProjectModel
import WordFiles

/// Why the chapters and scenes of a book begin where they do, kept beside the project so it can still be looked over
/// after the author has written on. Everything is tied to paragraphs and rows by identity, never by position.
public struct Findings: Hashable, Sendable, Codable {
    public typealias Reason = WordStructure.Reason

    /// A place that looked like a beginning, but not enough to divide the book there.
    public struct Hint: Hashable, Sendable, Codable {
        public enum Kind: Hashable, Sendable, Codable { case chapter, scene }
        public var kind: Kind
        public var reasons: [Reason]

        public var sentence: String { Findings.sentence(reasons) ?? "" }
    }

    /// Blank lines between two paragraphs.
    struct Gap: Hashable, Sendable, Codable {
        /// The paragraph below them.
        var next: UUID
        var count: Int
        /// Larger than usual, so it separates scenes whatever the others do.
        var isLarge: Bool
    }

    /// The reasons of every section and scene that came with the file. Empty for one that is simply the beginning.
    var sections: [UUID: [Reason]] = [:]
    var scenes: [UUID: [Reason]] = [:]
    /// By the paragraph where they are.
    var hints: [UUID: Hint] = [:]
    /// Titles that were lines of the text, by the section or scene. Those are words of the book, so they go back into
    /// the text when what they stand above goes. Only ever added to, so undo can bring back an earlier one.
    private var titles: [UUID: Set<String>] = [:]
    var gaps: [Gap] = []
    /// Blank lines that separate nothing stay in the text, because there are only a few.
    var keepsBlanks = false
    public internal(set) var asksAboutBlankLines = false

    init() {}

    /// - Parameter keepsBlanks: what blank lines are if they do not separate scenes. It must not depend on the answer.
    init(_ structure: WordStructure, _ made: WordImport, in manuscript: WordManuscript, keepsBlanks: Bool) {
        self.keepsBlanks = keepsBlanks
        let places = Dictionary(structure.places.map { ($0.paragraph, $0) }, uniquingKeysWith: { first, _ in first })
        let paragraphs = manuscript.paragraphs, project = made.project
        for (id, section) in project.sections {
            sections[id.uuid] = made.sections[id].flatMap { places[$0]?.reasons } ?? []
            if made.sections[id].flatMap({ places[$0]?.usesParagraphAsTitle }) == true { noteTitle(section.title.string, of: id.uuid) }
            for scene in section.scenes {
                guard let place = made.scenes[scene.id] else { continue }
                scenes[scene.id.uuid] = places[place]?.reasons
                if !scene.title.isEmpty { noteTitle(scene.title.string, of: scene.id.uuid) }
            }
        }
        /// The first paragraph from here on that is in the text.
        func block(from paragraph: Int) -> UUID? {
            (paragraph..<paragraphs.count).first { !paragraphs[$0].isBlank }.flatMap { made.blocks[$0]?.uuid }
        }
        var spaced = structure
        spaced.treatBlankLines(as: .spacing)
        let isLarge = Dictionary(spaced.places.map { ($0.paragraph, $0.choice == .scene) }, uniquingKeysWith: { first, _ in first })
        asksAboutBlankLines = structure.asksAboutBlankLines
        for place in structure.places {
            guard let next = block(from: place.paragraph) else { continue }
            if place.reasons == [.blankLine] {
                let end = paragraphs[place.paragraph...].firstIndex { !$0.isBlank } ?? place.paragraph
                gaps.append(Gap(
                    next: next, count: end - place.paragraph, isLarge: !keepsBlanks && isLarge[place.paragraph] == true
                ))
            } else if place.choice == .text, !place.reasons.isEmpty {
                hints[next] = Hint(kind: place.suggestion.isSection ? .chapter : .scene, reasons: place.reasons)
            }
        }
    }

    mutating func noteTitle(_ words: String, of id: UUID) { titles[id, default: []].insert(words) }

    /// Whether these words of a title stood in the text once.
    func isFromText(_ title: ExactString, of id: UUID) -> Bool { titles[id]?.contains(title.string) == true }

    /// Several reasons in one line: "Styled as “Heading 1”, starts on a new page".
    static func sentence(_ reasons: [Reason]) -> String? {
        guard let first = reasons.first?.sentence else { return nil }
        return ([first] + reasons.dropFirst().map { $0.sentence.prefix(1).lowercased() + $0.sentence.dropFirst() }).joined(separator: ", ")
    }
}

extension WordStructure {
    /// What blank lines are if they do not separate scenes: space to be left out, or, where there are only a few,
    /// empty paragraphs the author put there.
    var answerNo: BlankLines { blankLines == .spacing ? .spacing : .keep }
}
