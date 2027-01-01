import ProjectModel
import StoryMemory

/// What a title or a heading says of who tells what follows it.
struct Heading: Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        /// Nothing but a name, which may also be what the chapter is about.
        case name
        /// "Ilse's diary", "Letter from Ilse to Tobin", "Found on the quay, a notebook"
        case writing
        /// "Continued by the doctor"
        case told
        /// "Resumed by Tobin": whoever told it before.
        case resumed
    }

    var kind: Kind
    /// Whoever that is among the people of the book.
    var who: ItemID?
    /// What they are called there, to know them again. Nil where a piece of writing has nobody to its name.
    var key: String?

    /// Nil where the words say nothing of who tells. Only people the book knows can have written something, because in
    /// "Letter from Paris" nobody has. Whoever it is told by may be anybody: "the doctor".
    init?(_ text: String, _ language: FactLanguage, _ world: WorldID, _ record: StoryRecord) {
        let words = Words.read(text)
        func has(_ name: String, _ index: Int) -> Bool { words.indices.contains(index) && language.has(name, words[index].key.lowercased()) }
        func part(_ range: Range<Int>) -> String { String(text.words(at: words[range.lowerBound].range.lowerBound..<words[range.upperBound - 1].range.upperBound)) }
        /// The longest name that begins or ends at a word.
        func name(from start: Int) -> String? { (start..<words.count).prefix(5).reversed().map { part(start..<$0 + 1) }.first { record.isPerson($0, world) } }
        func name(to end: Int) -> String? {
            // What was "pasted in Ilse's diary" somebody else wrote.
            (max(0, end - 4)...end).first { record.isPerson(part($0..<end + 1), world) }.flatMap { has("in", $0 - 1) ? nil : part($0..<end + 1) }
        }
        func isOwned(_ index: Int) -> Bool { words[index].end > words[index].range.upperBound }

        if let by = words.indices.first(where: { has("by", $0) && has("toldBy", $0 - 1) }), by + 1 < words.count {
            // Up to the next sign, without the "the".
            let end = words.indices.dropFirst(by + 2).first { words[$0].gap.contains { ",:;—–(".contains($0) } } ?? words.count
            let first = has("article", by + 1) && by + 2 < end ? by + 2 : by + 1
            self.init(name(from: by + 1) ?? part(first..<end), has("resumed", by - 1) ? .resumed : .told, world, record)
        } else if let writing = words.indices.first(where: { has("writing", $0) }) {
            let owner = words.indices.first { index in index < words.count - 1 && isOwned(index) && (has("writing", index + 1) || has("writing", index + 2)) }.flatMap(name(to:))
            let from = words.indices.first { (has("from", $0) || has("by", $0) || has("of", $0)) && $0 > writing }.flatMap { name(from: $0 + 1) }
            // "Letter, Ilse Brandt to Tobin Hale"
            let before = words.indices.first { has("to", $0) && $0 > writing + 1 }.flatMap { to in (writing + 1..<to).lazy.compactMap(name(from:)).first }
            self.init(owner ?? from ?? before, .writing, world, record)
        } else if !words.isEmpty, record.isPerson(part(0..<words.count), world), !isOwned(words.count - 1) {
            self.init(part(0..<words.count), .name, world, record)
        } else {
            return nil
        }
    }

    private init(_ name: String?, _ kind: Kind, _ world: WorldID, _ record: StoryRecord) {
        let called = name.map { record.people(called: $0, world) } ?? []
        self.kind = kind
        who = called.count == 1 ? called[0].id : nil
        key = who?.description ?? name.map { name in
            let own = NameParts(name, record.nameWords).text
            return (own.isEmpty ? name : own).lowercased()
        }
    }

    /// Whether a line of the text stands there as a heading: a few words, and none without a capital that a heading wouldn't have.
    static func isHeading(_ page: Page) -> Bool {
        page.kind == .heading || Narration.kinds.contains(page.kind) && page.tokens.count <= 16 && page.tokens.contains { page.language.has("writing", $0.key) }
            && page.tokens.allSatisfy { $0.isCapitalised || $0.key.first?.isNumber == true || page.language.has("inHeading", $0.key) }
    }
}

extension StoryRecord {
    /// People with this name, whatever titles stand around it: "Miss Ilse Brandt".
    fileprivate func people(called name: String, _ world: WorldID) -> [StoryEntity] {
        let people = entities.filter { $0.world == world && $0.kind == .known(.person) && $0.isNamed }
        let called = people.filter { $0.isCalled(name) }, parts = NameParts(name, nameWords)
        return called.isEmpty ? people.filter { $0.names.contains { NameParts($0.text, nameWords).isSameName(as: parts) } } : called
    }

    fileprivate func isPerson(_ name: String, _ world: WorldID) -> Bool { !people(called: name, world).isEmpty }
}
