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
    case people([String])
    /// Who is still missing from this list.
    case morePeople([String], listed: [String])
    case places([String])
    /// Whatever happens, big or small.
    case events([String])
    /// Which of these events, given in the order they were told, are one scene.
    case together([String])
    /// Where the author says they don't know something yet.
    case open([String])
    /// Where a new chapter begins, given the scenes in story order.
    case chapters([String])
}

/// One answer, exactly as the model gave it. Numbers are counted from 1. Unused parts are empty.
public struct IdeaAnswer: Codable, Hashable, Sendable {
    /// A person, a place, an event or an open question, in a few words and the numbers they go with.
    public struct Thing: Codable, Hashable, Sendable {
        public var words: String
        public var pieces: [Int]
        public init(_ words: String, _ pieces: [Int]) { (self.words, self.pieces) = (words, pieces) }
    }

    public var things: [Thing] = []
    /// Events that are one scene.
    public var runs: [[Int]] = []
    /// Scenes that begin a chapter.
    public var starts: [Int] = []
    public init(things: [Thing] = [], runs: [[Int]] = [], starts: [Int] = []) {
        (self.things, self.runs, self.starts) = (things, runs, starts)
    }
}

/// Why something was not sorted. The text is always kept.
public enum IdeaProblem: String, Error, Codable, Hashable, Sendable {
    case noModel, notThisMac, switchedOff, downloading, unsupportedLanguage
    /// It would not read this part.
    case refused
    /// More than it can take at once. The reader asks again with less.
    case tooLong
    case busy, unreadable, failed
}
