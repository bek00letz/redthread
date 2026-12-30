import Foundation

/// A language model, wherever it runs. It is only ever asked to sort numbered pieces. Any words it sends back
/// are looked up in what the author said and thrown away if they are not there.
public protocol IdeaModel: Sendable {
    /// Changes whenever the model or the way it is asked changes.
    var name: String { get }
    /// Whether it can be asked about text in this language now. Throws an `IdeaProblem` if not.
    func check(_ text: String) throws
    func answer(_ question: IdeaQuestion) async throws -> IdeaAnswer
}

public enum IdeaQuestion: Codable, Hashable, Sendable {
    /// People, places and scenes in one go.
    case everything([String])
    case peopleAndPlaces([String])
    case scenes([String])
    /// What each piece is about, one by one.
    case labels([String])
    /// When each of these scenes happens, given in the order they were told.
    case order([String])
    case gaps([String])
    /// Which of the new ones may be one of those already there.
    case same(new: [String], known: [String])
    /// Where a new chapter begins, given the scenes in story order.
    case chapters([String])
}

/// One answer, exactly as the model gave it. Numbers are counted from 1. Unused parts are empty.
public struct IdeaAnswer: Codable, Hashable, Sendable {
    public struct Thing: Codable, Hashable, Sendable {
        public var words: String
        public var pieces: [Int]
        public init(_ words: String, _ pieces: [Int]) { (self.words, self.pieces) = (words, pieces) }
    }

    public struct Scene: Codable, Hashable, Sendable {
        public var title: String
        public var pieces: [Int]
        public init(_ title: String, _ pieces: [Int]) { (self.title, self.pieces) = (title, pieces) }
    }

    /// When a scene happens, next to the one told just before it.
    public enum When: String, Codable, Hashable, Sendable, CaseIterable { case first, before, after, last, notSaid }

    public struct Time: Codable, Hashable, Sendable {
        public var when: When
        /// The author's words that say so.
        public var clue: String
        public init(_ when: When, _ clue: String = "") { (self.when, self.clue) = (when, clue) }
    }

    public struct Gap: Codable, Hashable, Sendable {
        public var piece: Int
        public var missing: Missing
        public init(_ piece: Int, _ missing: Missing) { (self.piece, self.missing) = (piece, missing) }
    }

    public struct Pair: Codable, Hashable, Sendable {
        public var new: Int
        public var known: Int
        public init(_ new: Int, _ known: Int) { (self.new, self.known) = (new, known) }
    }

    public var people: [Thing] = []
    public var places: [Thing] = []
    public var scenes: [Scene] = []
    /// One for each scene.
    public var times: [Time] = []
    public var gaps: [Gap] = []
    public var pairs: [Pair] = []
    public var chapters: [Int] = []
    public init() {}
}

/// What was not said. The question itself is written elsewhere, from the author's sentence.
public enum Missing: String, Codable, Hashable, Sendable, CaseIterable { case who, `where`, when, why, whatHappens }

/// Why something was not sorted. The text is always kept.
public enum IdeaProblem: String, Error, Codable, Hashable, Sendable {
    case noModel, notThisMac, switchedOff, downloading, unsupportedLanguage
    /// It would not read this part.
    case refused
    /// More than it can take at once. The reader asks again with less.
    case tooLong
    case busy, unreadable, failed
}
