import ProjectModel
import ProjectSession
import StoryReading

/// Something to think about that the author's own book leaves open. Only a question: never an answer, never a reason.
public struct OwnQuestion: Hashable, Sendable, Identifiable {
    /// The same for the same question, also after the book was closed and opened again.
    public let id: String
    public let words: String
    /// The exact words of the book that raised it, and where they stand. A question that has none is not asked.
    public let raisedBy: Passage
    public let section: SectionID
    /// Whom or what a note about it belongs to.
    public let about: Subject
    /// Who may never be asked about again, by name. Nil where the author made the question themselves, and it stays.
    public let who: String?

    public init(id: String, _ words: String, raisedBy: Passage, in section: SectionID, about: Subject, who: String? = nil) {
        (self.id, self.words, self.raisedBy, self.section, self.about, self.who) = (id, words, raisedBy, section, about, who)
    }
}

/// Something that finds such questions, one kind each. Whatever is added later, such as a model that wonders about things
/// nobody explained, is one more of these and knows nothing of the others.
@MainActor
public protocol QuestionSource: AnyObject {
    /// All there is to ask now. Only called when the author asks.
    func questions() -> [OwnQuestion]
    /// Never this again. One undo.
    func neverAgain(_ question: OwnQuestion) throws
}

extension QuestionSource {
    public func neverAgain(_ question: OwnQuestion) throws {}
}

/// The holes in the text, in the author's own words. One stays open whatever is jotted down about it: that isn't the text.
public final class HoleQuestions: QuestionSource {
    private let session: ProjectSession
    public init(_ session: ProjectSession) { self.session = session }

    public func questions() -> [OwnQuestion] {
        let project = session.project, contents = Contents(project)
        return project.holes.compactMap { hole in
            guard let section = project.sections[hole.section], let words = section.passage(in: hole.block, hole.range) else { return nil }
            // Not by its number in the paragraph, which changes when one before it is filled. The words themselves have no
            // business in what this Mac remembers, so they only leave a number behind.
            let mark = hole.words.utf8.reduce(UInt64(0xCBF2_9CE4_8422_2325)) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
            return OwnQuestion(
                id: "hole \(hole.block) \(String(mark, radix: 36))", Self.withCapital(hole.words), raisedBy: words, in: hole.section,
                about: contents.subject(of: section.owner(of: hole.block), in: project)
            )
        }
    }
}

extension HoleQuestions {
    /// As the author wrote it, and never rephrased. It only begins with a capital, because it stands by itself here. What isn't
    /// a question gets no question mark.
    static func withCapital(_ words: String) -> String {
        guard let first = words.firstIndex(where: { $0.isLetter || $0.isNumber }) else { return words }
        return words[..<first] + words[first].uppercased() + words[words.index(after: first)...]
    }
}

/// People and places that come up often while next to nothing is known about them.
public final class LittleKnownQuestions: QuestionSource {
    private let reader: BookReader
    public init(_ reader: BookReader) { self.reader = reader }

    public func questions() -> [OwnQuestion] {
        reader.littleKnown.map { one in
            OwnQuestion(id: "more \(one.id)", "Tell me more about \(one.name)", raisedBy: one.passage, in: one.section, about: .item(one.id), who: one.name)
        }
    }

    public func neverAgain(_ question: OwnQuestion) throws { try reader.leaveAlone(ItemID(question.about.uuid)) }
}

/// Which question comes next.
enum NextQuestion {
    /// Each source has the same chance, however many questions it has, so forty holes don't hide two people. Within one it is
    /// chance too, and not the first in the book. What was asked lately waits until everything else was.
    /// - Parameters:
    ///   - asked: lately, the last one at the end.
    ///   - current: the one on the screen, which is never the next.
    static func choose(
        among sources: [[OwnQuestion]], asked: [String], current: String? = nil, _ dice: inout some RandomNumberGenerator
    ) -> OwnQuestion? {
        let open = sources.map { $0.filter { $0.id != current } }, known = Set(asked)
        if let fresh = open.map({ $0.filter { !known.contains($0.id) } }).filter({ !$0.isEmpty }).randomElement(using: &dice) { return fresh.randomElement(using: &dice) }
        // All of them were. The one that was asked longest ago.
        let when = Dictionary(asked.enumerated().map { ($1, $0) }) { $1 }
        return open.joined().min { when[$0.id] ?? -1 < when[$1.id] ?? -1 }
    }
}
