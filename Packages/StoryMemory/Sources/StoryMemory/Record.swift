import ProjectModel

public enum EntityKind: String, Codable, Hashable, Sendable, CaseIterable {
    case person, place
}

/// What a name names, as far as anybody can tell. There is no guess in `unknown`, and no way to compare this with
/// `.person` alone, so whoever uses it has to say what happens to a name of which nobody knows.
public enum FoundKind: Hashable, Sendable {
    case known(EntityKind)
    /// A name, and either nothing shows of what, or the text is read both ways. Only the author can say.
    case unknown
}

extension FoundKind: Codable {
    public init(from decoder: any Decoder) throws {
        let name = try decoder.singleValueContainer().decode(String.self)
        if name == "unknown" { self = .unknown; return }
        guard let kind = EntityKind(rawValue: name) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "No kind: \(name)"))
        }
        self = .known(kind)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .known(let kind): try container.encode(kind.rawValue)
        case .unknown: try container.encode("unknown")
        }
    }
}

/// How sure the memory is. Only `certain` may ever be treated as settled, and only the author makes anything certain.
public enum Certainty: Int, Codable, Hashable, Sendable, Comparable, CaseIterable {
    /// Not joined, not assumed. The author decides.
    case question
    /// The best reading of the text, shown as found and never as fact.
    case likely
    /// The author said so.
    case certain

    public static func < (left: Certainty, right: Certainty) -> Bool { left.rawValue < right.rawValue }
}

/// Why something was joined, or why it is in doubt. The app puts these into words, and can sort by them:
/// `usedInSameChapter` and `wholeSentence` are the strongest signs the text gives.
public enum Reason: String, Codable, Hashable, Sendable {
    // For
    case author
    /// The name this person or place goes by here. Says nothing about how sure it is.
    case mainName
    /// Only the spelling links this to the chapter where the name first appears.
    case sameSpelling
    /// Several have this name, and the author said of whom it speaks in the same scene or chapter.
    case saidNearby
    case firstName
    case surname
    case fullerName
    /// "Lizzy" is a short form of Elizabeth.
    case shortForm
    case withTitle
    case usedInSameChapter
    case onlyOneInChapter
    case otherAlphabet
    case modelSuggests
    /// Plain rules found it. Together with `modelSuggests` the two agree, and neither knew what the other said.
    case plainRules
    case secondOpinionAgrees
    case textSaysInside
    /// The words are a sentence of their own: "Larkhouse stood in Upper Sallow."
    case wholeSentence
    case nameContainsPlace
    // Against
    case modelDisagrees
    case secondOpinionDisagrees
    case severalShareThisName
    case mayBeAnOrdinaryWord
    case mayBeADate
    /// "The Marta" may be a boat, "a Paul" somebody else, and "Rose petals" are no Rose.
    case mayBeSomethingElse
    case partOfALongerName
    case inCapitals
    case onlyStartsSentences
    case readAsPersonAndPlace
    /// It is used like a name, but nothing shows of what.
    case kindUnknown
    case impliedOnly
    case conflictsWithAnotherPlace
}

/// A certainty and its reasons.
///
/// Whether two uses of a name mean one person depends on what the text means, which no rule and no model can
/// settle. So the only certain judgement there is, is `author`. Everything found is built from `Found`, which
/// has no such case, and nothing can raise a judgement once it is made.
public struct Judgement: Hashable, Sendable {
    /// All that the text, a model or a second opinion can ever amount to.
    public enum Found: Hashable, Sendable {
        case question, likely
    }

    public private(set) var certainty: Certainty
    public private(set) var reasons: [Reason]

    /// The author said so. Use it only for an answer, or for what the author's own item says.
    public static let author = Judgement(certainty: .certain, reasons: [.author])

    public init(_ found: Found, _ reasons: [Reason]) {
        self.init(certainty: found.certainty, reasons: reasons)
    }

    private init(certainty: Certainty, reasons: [Reason]) {
        self.certainty = certainty
        self.reasons = reasons
    }

    func lowered(to limit: Found, because reason: Reason) -> Judgement {
        Judgement(certainty: min(certainty, limit.certainty), reasons: reasons).adding(reason)
    }

    func adding(_ reason: Reason) -> Judgement {
        Judgement(certainty: certainty, reasons: reasons.contains(reason) ? reasons : reasons + [reason])
    }
}

extension Judgement.Found {
    fileprivate var certainty: Certainty { self == .likely ? .likely : .question }
}

/// One place in the text where a person or place is named.
public struct Mention: Hashable, Sendable {
    /// Where that is in the book, to say what comes first and what is in one scene.
    public struct Spot: Hashable, Sendable, Comparable {
        public var scene = 0, paragraph = 0, start = 0

        public init(scene: Int = 0, paragraph: Int = 0, start: Int = 0) { (self.scene, self.paragraph, self.start) = (scene, paragraph, start) }
        public static func < (one: Spot, two: Spot) -> Bool { (one.paragraph, one.start) < (two.paragraph, two.start) }
    }

    public var section: SectionID
    /// Paragraph, UTF-16 range and the exact words, without a possessive ending.
    public var passage: Passage
    /// Whether these words mean this person or place.
    public var judgement: Judgement
    public var spot = Spot()
    /// What the words beside the name say, where several may have it.
    public var side: Side?
    /// Nobody knows which of several with this name is meant.
    public var isOpen: Bool { judgement.certainty == .question && judgement.reasons.contains(.severalShareThisName) }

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
    /// Unknown where only the author can say. Then it has mentions and nothing that only a person or a place can have.
    public var kind: FoundKind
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
        /// Do several people or places share this name? With how many the text speaks of, or two.
        case shared(ItemID, Int)
        /// Several do. Which of them is meant at this one place? The first one holds it until then.
        case meant(ItemID, [ItemID])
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

extension MemoryQuestion {
    /// Whether somebody is one or several, because of these words.
    public init(isOne id: ItemID, or count: Int = 2, in world: WorldID, evidence: [Passage]) {
        self.init(.shared(id, count), in: world, [.severalShareThisName], evidence: evidence)
    }

    /// The one place that gives a question its identity, so that it is the same one whoever asks it.
    public init(_ subject: Subject, in world: WorldID, _ reasons: [Reason], evidence: [Passage]) {
        let id = switch subject {
        case .same(let one, let two): "same \([one, two].map(\.description).sorted().joined(separator: " "))"
        case .which(let one, let options): "which \(one) \(options.map(\.description).sorted().joined(separator: " "))"
        case .kind(let one): "kind \(one)"
        case .shared(let one, _): "shared \(one)"
        // One for each scene, for which its first open place stands.
        case .meant: "meant \(evidence.first.map { "\($0.block) \($0.quote)" } ?? "")"
        case .inside(let inner, let outer): "inside \(inner) \(outer)"
        }
        self.init(id: id, world: world, subject: subject, reasons: reasons, evidence: evidence)
    }
}

/// Everything known about who and where. A cache: it can always be worked out again from the text and the
/// author's answers, so it never goes into the project file.
public struct StoryRecord: Hashable, Sendable {
    public var entities: [StoryEntity] = []
    public var containments: [Containment] = []
    public var questions: [MemoryQuestion] = []
    /// Names that several have.
    public var shared: [SharedName] = []
    /// Words that several may be behind one card, though nothing says so outright: "Old Tom" beside "Tom".
    public var hints: [ItemID: [Passage]] = [:]
    /// Which words around a name are not the name, in the languages of this project.
    public var nameWords = NameWords()

    public init() {}

    public func sharedName(of id: ItemID) -> SharedName? { shared.first { $0.all.contains(id) } }

    /// The words that show or may show that several are behind one card, and how many that would be.
    public func signsOfSeveral(_ id: ItemID) -> (count: Int, words: [Passage]) {
        for question in questions { if case .shared(id, let count) = question.subject { return (count, question.evidence) } }
        return (2, hints[id] ?? [])
    }

    /// Everyone who may be meant where only this one was found: all who share the name, if it isn't sure who that is.
    public func whoMayBeMeant(by id: ItemID) -> [ItemID] {
        if let shared = sharedName(of: id) { return shared.people }
        for question in questions where question.reasons.contains(.severalShareThisName) {
            if case .which(id, let options) = question.subject { return options }
        }
        return [id]
    }

    public func entity(_ id: ItemID) -> StoryEntity? { entities.first { $0.id == id } }

    /// Everyone and everywhere with this name. More than one when a name is shared. Whoever has it with these very capitals
    /// comes first: the others count only if there is nobody like that.
    public func entities(named name: String, in world: WorldID) -> [StoryEntity] {
        let called = entities.filter { $0.world == world && $0.isCalled(name) }, exact = called.filter { $0.names.contains { $0.text == name } }
        return exact.isEmpty ? called : exact
    }
}

extension StoryEntity {
    /// Whether this is one of their names. A script has "MARTA" above her lines and "Marta" between them, so capitals say nothing.
    public func isCalled(_ name: String) -> Bool { names.contains { $0.text.isSameName(as: name) } }
}

extension String {
    /// Whether two names differ in nothing but their capitals.
    public func isSameName(as other: String) -> Bool { self == other || uppercased() == other.uppercased() }
}
