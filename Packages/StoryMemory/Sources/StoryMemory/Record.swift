import ProjectModel

public enum EntityKind: String, Codable, Hashable, Sendable, CaseIterable {
    case person, place
}

/// How sure the memory is. Only `certain` may ever be treated as settled.
public enum Certainty: Int, Codable, Hashable, Sendable, Comparable, CaseIterable {
    /// Not joined, not assumed. The author decides.
    case question
    /// The best reading of the text, shown as found and never as fact.
    case likely
    /// The author said so, or the text leaves no other ordinary reading.
    case certain

    public static func < (left: Certainty, right: Certainty) -> Bool { left.rawValue < right.rawValue }
}

/// Why something was joined, or why it is in doubt. The app puts these into words.
public enum Reason: String, Codable, Hashable, Sendable {
    // For
    case author
    case mainName
    case sameSpelling
    case firstName
    case surname
    case fullerName
    case withTitle
    case usedInSameChapter
    case onlyOneInChapter
    case otherAlphabet
    case modelSuggests
    case secondOpinionAgrees
    case textSaysInside
    case nameContainsPlace
    // Against
    case modelDisagrees
    case secondOpinionDisagrees
    case severalShareThisName
    case mayBeAnOrdinaryWord
    case mayBeADate
    case partOfALongerName
    case inCapitals
    case onlyStartsSentences
    case readAsPersonAndPlace
    case impliedOnly
    case conflictsWithAnotherPlace
}

public struct Judgement: Hashable, Sendable {
    public var certainty: Certainty
    public var reasons: [Reason]

    public init(_ certainty: Certainty, _ reasons: [Reason]) {
        self.certainty = certainty
        self.reasons = reasons
    }

    /// Never raises the certainty.
    func lowered(to limit: Certainty, because reason: Reason) -> Judgement {
        Judgement(min(certainty, limit), reasons.contains(reason) ? reasons : reasons + [reason])
    }
}

/// One place in the text where a person or place is named.
public struct Mention: Hashable, Sendable {
    public var section: SectionID
    /// Paragraph, UTF-16 range and the exact words, without a possessive ending.
    public var passage: Passage
    /// Whether these words mean this person or place.
    public var judgement: Judgement

    public init(section: SectionID, passage: Passage, judgement: Judgement) {
        self.section = section
        self.passage = passage
        self.judgement = judgement
    }
}

/// One way a person or place is written, and why it is thought to be theirs.
public struct FoundName: Hashable, Sendable {
    public var text: String
    public var judgement: Judgement

    public init(_ text: String, _ judgement: Judgement) {
        self.text = text
        self.judgement = judgement
    }
}

public struct StoryEntity: Hashable, Sendable, Identifiable {
    /// The same across readings. It is the project item's own identity once the author has one.
    public var id: ItemID
    public var world: WorldID
    public var kind: EntityKind
    /// Whether this is a person or place at all, and the right one of the two.
    public var kindJudgement: Judgement
    /// False for someone known only as "the captain" or "her father".
    public var isNamed: Bool
    /// The main name comes first.
    public var names: [FoundName]
    /// In reading order.
    public var mentions: [Mention]

    /// The main name, or the words used for someone without one.
    public var label: String { names.first?.text ?? "" }
}

/// One place inside another, because the text or the author says so.
public struct Containment: Hashable, Sendable {
    public var inner: ItemID
    public var outer: ItemID
    public var judgement: Judgement
    /// The words that say it. Empty when it came from the author.
    public var evidence: [Passage]
}

/// Something only the author can settle. Nothing was joined or assumed.
public struct MemoryQuestion: Hashable, Sendable, Identifiable {
    public enum Subject: Hashable, Sendable {
        /// Are these two one?
        case same(ItemID, ItemID)
        /// Which of these does the first one mean?
        case which(ItemID, [ItemID])
        /// Is this a person, a place, or neither?
        case kind(ItemID)
        /// Do several people or places share this name?
        case shared(ItemID)
        /// Is the first place inside the second?
        case inside(ItemID, ItemID)
    }

    /// The same question has the same identity in the next reading.
    public var id: String
    public var world: WorldID
    public var subject: Subject
    public var reasons: [Reason]
    public var evidence: [Passage]
}

/// Everything known about who and where. A cache: it can always be worked out again from the text and the
/// author's answers, so it never goes into the project file.
public struct StoryRecord: Hashable, Sendable {
    public var entities: [StoryEntity] = []
    public var containments: [Containment] = []
    public var questions: [MemoryQuestion] = []

    public init() {}

    public func entity(_ id: ItemID) -> StoryEntity? { entities.first { $0.id == id } }

    /// Everyone and everywhere with this name. More than one when a name is shared.
    public func entities(named name: String, in world: WorldID) -> [StoryEntity] {
        entities.filter { $0.world == world && $0.names.contains { $0.text == name } }
    }
}
