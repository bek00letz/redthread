import Foundation

/// A story world: the scope of the memory. Two people called Anna in two worlds are two people.
public struct World: Hashable, Sendable, Identifiable {
    public package(set) var id: WorldID
    public var name: ExactString
    public var extras: JSONObject

    public init(id: WorldID, name: ExactString = "", extras: JSONObject = JSONObject()) {
        self.id = id
        self.name = name
        self.extras = extras
    }
}

/// A person, place, question, clue or anything else the project remembers.
///
/// This is only the permanent identity and what the author said. Facts found by reading the text
/// can be found again, so they live in the app's cache and never in the project.
public struct StoryItem: Hashable, Sendable, Identifiable {
    public struct OtherName: Hashable, Sendable {
        public var text: ExactString
        public var language: LanguageTag?
        public var extras: JSONObject

        public init(_ text: ExactString, language: LanguageTag? = nil, extras: JSONObject = JSONObject()) {
            self.text = text
            self.language = language
            self.extras = extras
        }
    }

    public package(set) var id: ItemID
    public package(set) var world: WorldID
    public var name: ExactString
    public var otherNames: [OtherName]
    public var note: ExactString
    /// What the reading last said this is. Nil when the author added it.
    /// Only a starting point: an author's kind is a decision and is stored with the decisions.
    public var foundAs: Finding?
    /// The place this is inside of, for rooms in buildings in towns.
    public package(set) var within: ItemID?
    /// Items the author said are the same as this one. Links to them lead here.
    public package(set) var absorbed: [StoryItem]
    public var extras: JSONObject

    public init(
        id: ItemID, world: WorldID, name: ExactString, otherNames: [OtherName] = [], note: ExactString = "",
        foundAs: Finding? = nil, within: ItemID? = nil, absorbed: [StoryItem] = [], extras: JSONObject = JSONObject()
    ) {
        self.id = id
        self.world = world
        self.name = name
        self.otherNames = otherNames
        self.note = note
        self.foundAs = foundAs
        self.within = within
        self.absorbed = absorbed
        self.extras = extras
    }

    package var allIDs: [ItemID] { [id] + absorbed.flatMap(\.allIDs) }

    /// Takes one of those that became part of this one out again.
    mutating func takeOut(_ id: ItemID) -> StoryItem? {
        if let index = absorbed.firstIndex(where: { $0.id == id }) { return absorbed.remove(at: index) }
        for index in absorbed.indices { if let found = absorbed[index].takeOut(id) { return found } }
        return nil
    }
}

/// Points at anything that can carry a decision or stand on the board.
public struct Subject: Hashable, Sendable {
    public struct Form: OpenName {
        public let name: ExactString
        public init(name: ExactString) { self.name = name }

        public static let item: Form = "item"
        public static let scene: Form = "scene"
        public static let section: Form = "section"
        public static let picture: Form = "picture"
    }

    public var form: Form
    public var uuid: UUID

    public init(form: Form, uuid: UUID) {
        self.form = form
        self.uuid = uuid
    }

    public static func item(_ id: ItemID) -> Subject { Subject(form: .item, uuid: id.uuid) }
    public static func scene(_ id: SceneID) -> Subject { Subject(form: .scene, uuid: id.uuid) }
    public static func section(_ id: SectionID) -> Subject { Subject(form: .section, uuid: id.uuid) }
    public static func picture(_ id: PictureID) -> Subject { Subject(form: .picture, uuid: id.uuid) }
}

/// Something the author decided about the story record. Reading the text again never changes it.
public struct Decision: Hashable, Sendable, Identifiable {
    public struct Kind: OpenName {
        public let name: ExactString
        public init(name: ExactString) { self.name = name }

        public static let onPurpose: Kind = "on-purpose"
        public static let notDecided: Kind = "not-decided"
        public static let missed: Kind = "missed"
        public static let differentThings: Kind = "different-things"

        // What the author told the memory about words in one story world. `names` holds the words.
        /// Two names of one person or place.
        public static let sameThing: Kind = "same-thing"
        /// Everyone written this way is one person, or one place.
        public static let onlyOne: Kind = "only-one"
        public static let notAName: Kind = "not-a-name"
        /// `answer` says what the name is, spelled like a `Finding`.
        public static let isA: Kind = "is-a"
        /// The passages mean the subject. It may not be an item of the project yet.
        public static let mention: Kind = "mention"
        /// The first name is a place inside the second.
        public static let inside: Kind = "inside"
        public static let notInside: Kind = "not-inside"
        /// What two people are to each other. `answer` says it, and is said of the first one. The passages are the words that say so.
        public static let related: Kind = "related"
        public static let notRelated: Kind = "not-related"

        // Who tells the book by "I". They hang on sections and scenes and not on words, so they hold however those are rewritten.
        /// Whoever tells the sections and scenes among the subjects is the item among them, and with it whatever else the same one tells.
        public static let toldBy: Kind = "told-by"
        /// Somebody else tells the subjects.
        public static let toldApart: Kind = "told-apart"

        /// The subject has died. The author says so; nothing in the book is read for it.
        public static let died: Kind = "died"
        /// Where the author put the subject on a board that draws itself. `answer` says which board and where on it.
        public static let standsAt: Kind = "stands-at"

        /// One word, in `names`, that is spelled the way the author wants, wherever it stands in the book. So it has no world.
        public static let spelledRight: Kind = "spelled-right"

        // What the words in one passage say. Whoever is the subject may not be an item of the project yet; `names` then
        // holds what they are called.
        /// The words say this about the subject. `answer` is what sort of fact it is.
        public static let fact: Kind = "fact"
        /// The words are not about the subject.
        public static let notAbout: Kind = "not-about"
        /// The words say nothing about anyone.
        public static let misread: Kind = "misread"
        /// The words in the passages don't match, and that's how it should be.
        public static let stillFits: Kind = "still-fits"

        // The same four about what was concluded from the words, and not about the words themselves. They have names of
        // their own, because a program that doesn't know `conclusions` would take the others to be about all of the words.
        public static let concludedFact: Kind = "concluded-fact"
        public static let concludedNotAbout: Kind = "concluded-not-about"
        public static let concludedMisread: Kind = "concluded-misread"
        public static let concludedStillFits: Kind = "concluded-still-fits"

        // When things happen.
        /// The date the story hangs on.
        public static let timeAnchor: Kind = "time-anchor"
        /// This really happened then, so it stays when the story moves.
        public static let realHistory: Kind = "real-history"
        public static let notADate: Kind = "not-a-date"
        /// The first passage is a distance in time, counted from the second.
        public static let countedFrom: Kind = "counted-from"
        public static let sameTime: Kind = "same-time"
        /// `answer` is the date of the subject's birth.
        public static let born: Kind = "born"

        // A question without an answer. `answer` is the kind of decision that would settle it, and `passages` and `names`
        // are what it was about.
        /// Not now. `comesBack` is the first day it may be asked again.
        public static let later: Kind = "later"
        public static let neverAsk: Kind = "never-ask"
    }

    public package(set) var id: DecisionID
    public var kind: Kind
    public var subjects: [Subject]
    public var passages: [Passage]
    public var answer: ExactString
    /// Words the decision is about wherever they are written, in the order its kind gives them.
    /// They follow a rename, not a change to one place in the text.
    public var names: [ExactString]
    /// Where the names mean this. Set whenever there are names, unless they are only words and nobody's name.
    public var world: WorldID?
    /// The day on the author's calendar from which a question may be asked again.
    public var comesBack: CalendarDay?
    /// Really happened, so it stays when the story moves.
    public var isReal: Bool
    /// What was concluded from each passage, in the same order. Empty text where the words themselves are meant.
    public var conclusions: [ExactString]
    public var extras: JSONObject

    public init(
        id: DecisionID, kind: Kind, subjects: [Subject] = [], passages: [Passage] = [],
        answer: ExactString = "", names: [ExactString] = [], world: WorldID? = nil, comesBack: CalendarDay? = nil,
        isReal: Bool = false, conclusions: [ExactString] = [], extras: JSONObject = JSONObject()
    ) {
        self.id = id
        self.kind = kind
        self.subjects = subjects
        self.passages = passages
        self.answer = answer
        self.names = names
        self.world = world
        self.comesBack = comesBack
        self.isReal = isReal
        self.conclusions = conclusions
        self.extras = extras
    }
}

/// The author gave this subject a kind. It wins over whatever the reading says, now and later.
public struct KindAssignment: Hashable, Sendable {
    public var subject: Subject
    public var kind: KindID
    public var extras: JSONObject

    public init(subject: Subject, kind: KindID, extras: JSONObject = JSONObject()) {
        self.subject = subject
        self.kind = kind
        self.extras = extras
    }
}

// MARK: - Storage

extension World: Storable {
    public init(json: JSON, place: String) throws {
        var fields = try FieldReader(json, place: place)
        id = try fields.requiredIdentity("id")
        name = try fields.text("name") ?? ""
        extras = fields.rest
    }

    public var json: JSON {
        var fields = FieldWriter()
        fields.set("id", id)
        fields.set("name", text: name)
        return fields.finish(extras)
    }
}

extension StoryItem: Storable {
    public init(json: JSON, place: String) throws {
        var fields = try FieldReader(json, place: place)
        id = try fields.requiredIdentity("id")
        world = try fields.requiredIdentity("world")
        name = try fields.text("name") ?? ""
        otherNames = try fields.list("otherNames")
        note = try fields.text("note") ?? ""
        foundAs = try fields.name("foundAs")
        within = try fields.identity("within")
        absorbed = try fields.list("sameAs")
        extras = fields.rest
    }

    public var json: JSON {
        var fields = FieldWriter()
        fields.set("id", id)
        fields.set("world", world)
        fields.set("name", text: name)
        fields.set("otherNames", otherNames)
        fields.set("note", text: note)
        fields.set("foundAs", name: foundAs)
        fields.set("within", within)
        fields.set("sameAs", absorbed)
        return fields.finish(extras)
    }
}

extension StoryItem.OtherName: Storable {
    public init(json: JSON, place: String) throws {
        var fields = try FieldReader(json, place: place)
        text = try fields.requiredText("text")
        language = try fields.name("language")
        extras = fields.rest
    }

    public var json: JSON {
        var fields = FieldWriter()
        fields.set("text", .string(text))
        fields.set("language", name: language)
        return fields.finish(extras)
    }
}

/// Written as one word, such as "item:0b5c…", so a kind of subject from a newer version is kept as it is.
extension Subject: Storable {
    public init(json: JSON, place: String) throws {
        guard case .string(let text) = json, let colon = text.string.lastIndex(of: ":"),
              let uuid = UUID(uuidString: String(text.string[text.string.index(after: colon)...]))
        else { throw FormatError(place: place, reason: "is not a subject") }
        self.init(form: Form(name: ExactString(String(text.string[..<colon]))), uuid: uuid)
    }

    public var json: JSON {
        .string(ExactString("\(form):\(uuid.uuidString.lowercased())"))
    }
}

extension Decision: Storable {
    public init(json: JSON, place: String) throws {
        var fields = try FieldReader(json, place: place)
        id = try fields.requiredIdentity("id")
        kind = Kind(name: try fields.requiredText("kind"))
        subjects = try fields.list("subjects")
        passages = try fields.list("passages")
        answer = try fields.text("answer") ?? ""
        names = try fields.texts("names")
        world = try fields.identity("world")
        // What can't be read here must not cost the author the rest of the answer. It stays as it is, among the unknown.
        if case .string(let text)? = fields.rest["comesBack"], let day = CalendarDay(text.string) {
            comesBack = day
            _ = fields.value("comesBack")
        }
        isReal = fields.rest["real"] == .bool(true)
        if isReal { _ = fields.value("real") }
        conclusions = []
        if case .array(let values)? = fields.rest["conclusions"], !values.isEmpty {
            let texts = values.compactMap { value in if case .string(let text) = value { text } else { nil } }
            if texts.count == values.count {
                conclusions = texts
                _ = fields.value("conclusions")
            }
        }
        extras = fields.rest
    }

    public var json: JSON {
        var fields = FieldWriter()
        fields.set("id", id)
        fields.set("kind", name: kind)
        fields.set("subjects", subjects)
        fields.set("passages", passages)
        fields.set("answer", text: answer)
        fields.set("names", texts: names)
        fields.set("world", world)
        fields.set("comesBack", text: comesBack.map { ExactString($0.description) })
        if isReal { fields.set("real", .bool(true)) }
        fields.set("conclusions", texts: conclusions)
        return fields.finish(extras)
    }
}

extension KindAssignment: Storable {
    public init(json: JSON, place: String) throws {
        var fields = try FieldReader(json, place: place)
        guard let subject = fields.value("subject") else {
            throw FormatError(place: "\(place).subject", reason: "is missing")
        }
        self.subject = try Subject(json: subject, place: "\(place).subject")
        kind = try fields.requiredIdentity("kind")
        extras = fields.rest
    }

    public var json: JSON {
        var fields = FieldWriter()
        fields.set("subject", subject.json)
        fields.set("kind", kind)
        return fields.finish(extras)
    }
}
