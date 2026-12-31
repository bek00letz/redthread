import ProjectModel
import ProjectSession
import Renaming
import StoryMemory
import StoryReading

/// What the author said so far about a new name for somebody or somewhere. Nothing of it is kept before they press the button.
public struct RenameDraft: Hashable, Sendable {
    public enum Answer: Hashable, Sendable { case change, keep }
    public enum Group: Hashable, Sendable { case look, sure, notes, stays }

    public let item: ItemID
    /// The new name.
    public var name = ""
    /// Their other names, where the author wrote something else than the app suggests. Empty keeps it.
    public var forms: [String: String] = [:]
    /// Spellings of which they said whether everyone written this way is this one.
    public var everyone: [String: Bool] = [:]
    /// By place.
    public var answers: [RenamePlan.Entry.ID: Answer] = [:]
    /// Groups they opened or closed.
    public var turned: Set<Group> = []

    public init(_ item: ItemID) { self.item = item }

    /// Every name they have, and what it becomes.
    func newName(for entity: StoryEntity) -> NewName {
        var new = NewName(for: entity, to: name)
        for index in new.forms.indices where new.forms[index].role != .full {
            let form = new.forms[index]
            if let own = forms[form.old] { new.forms[index] = NameForm(form.role, form.old, to: own) }
        }
        return new
    }

    private static func words(_ form: String) -> Set<Substring> { Set(form.split(whereSeparator: \.isWhitespace)) }

    /// Nil as long as there is no new name, or there is nobody by that identity any more.
    public func plan(in reading: BookReading, project: Project, _ renamer: Renamer = Renamer()) -> RenamePlan? {
        guard name.contains(where: { !$0.isWhitespace }), let entity = reading.entity(item) else { return nil }
        let new = newName(for: entity), said = everyone.filter(\.value).keys.map { Self.words($0) }
        // If every "Marta" is this one, so is every "Marta Vance".
        let settled = new.forms.map(\.old).filter { form in said.contains { $0.isSubset(of: Self.words(form)) } }
        return renamer.plan(new, in: project, record: reading.record, settled: Set(settled))
    }
}

/// The places where a name stands, as they will read once it is another one: first those only the author can decide, then the
/// others. In words and in order, like the cards.
public struct RenameList: Sendable {
    public struct Heading: Hashable, Sendable {
        public var group: RenameDraft.Group
        public var title: String
        public var count: Int
        public var isOpen: Bool
    }

    /// One answer for every place that is written like this and has nothing beside it that speaks against it.
    public struct Everyone: Hashable, Sendable {
        public var form: String
        public var question: String
        public var places: String
    }

    public struct Chapter: Hashable, Sendable {
        public var group: RenameDraft.Group
        public var section: SectionID?
        public var title: String
        public var places: [RenamePlan.Entry.ID]
        /// How many of them will change.
        public var ticked: Int
    }

    public struct Place: Hashable, Sendable, Identifiable {
        public var group: RenameDraft.Group
        public var id: RenamePlan.Entry.ID
        public var sentence: FoundSentence
        /// "Title", where it isn't in the text.
        public var spot: String?
        /// Why the author has to look at it, or why it stays.
        public var reason: String?
        /// Nil as long as they haven't said anything about one that only they can decide.
        public var answer: RenameDraft.Answer?
        /// Without new words there is nothing to change it to.
        public var canChange: Bool
    }

    public enum Row: Hashable, Sendable, Identifiable {
        case heading(Heading), everyone(Everyone), chapter(Chapter), place(Place)
        /// Something else that stays, in a sentence.
        case note(String)

        public enum ID: Hashable, Sendable {
            case heading(RenameDraft.Group), everyone(String), chapter(RenameDraft.Group, SectionID?), place(RenamePlan.Entry.ID), note(String)
        }

        public var id: ID {
            switch self {
            case .heading(let one): .heading(one.group)
            case .everyone(let one): .everyone(one.form)
            case .chapter(let one): .chapter(one.group, one.section)
            case .place(let one): .place(one.id)
            case .note(let words): .note(words)
            }
        }
    }

    public struct Form: Hashable, Sendable {
        public var old: String
        public var new: String
    }

    /// The other names they have, and what becomes of them.
    public private(set) var forms: [Form] = []
    public private(set) var rows: [Row] = []
    /// What will change, for `RenamePlan.apply`.
    public private(set) var changes: [RenamePlan.Entry] = []
    /// How many places in the book will change. The name on the card isn't one of them.
    public private(set) var count = 0
    /// Places that wait for an answer. They stay as they are.
    public private(set) var open = 0
    public let title: String
    /// Said in the place of the list.
    public private(set) var nothing: String?
    /// Said beside the button.
    public private(set) var remark: String?
    public private(set) var button = "Change"

    public init(_ draft: RenameDraft, _ plan: RenamePlan?, in reading: BookReading, project: Project, chapter: (SectionID) -> String) {
        let entity = reading.entity(draft.item), old = entity?.label ?? ""
        title = "Rename \(old)"
        guard let entity, let plan else {
            nothing = "Type the new name. Every place is shown here before anything changes."
            return
        }
        forms = plan.name.forms.filter { $0.role != .full }.map { Form(old: $0.old, new: $0.new ?? "") }
        let isOwn = { (entry: RenamePlan.Entry) in entry.reasons == [.itsOwnName] }
        let (own, sure) = (plan.sure.filter(isOwn), plan.sure.filter { !isOwn($0) })
        // What only waits for one answer about everyone with this name isn't asked place by place.
        let waiting = Dictionary(grouping: plan.look.filter { Self.isOnlyLikely($0) }) { $0.form(of: plan.name) ?? "" }.filter { draft.everyone[$0.key] == nil && $0.value.count > 1 && !$0.key.isEmpty }
        let look = plan.look.filter { entry in !Self.isOnlyLikely(entry) || waiting[entry.form(of: plan.name) ?? ""] == nil }

        func answer(_ entry: RenamePlan.Entry, _ group: RenameDraft.Group) -> RenameDraft.Answer? {
            entry.new == nil ? .keep : draft.answers[entry.id] ?? (group == .look ? nil : group == .stays ? .keep : .change)
        }
        let groups: [(RenameDraft.Group, [RenamePlan.Entry])] = [
            (.look, look), (.sure, sure.filter { !$0.isNote }), (.notes, sure.filter(\.isNote)), (.stays, plan.leftAlone),
        ]
        changes = own + groups.flatMap { group, entries in entries.filter { answer($0, group) == .change } }
        count = changes.count - own.count
        open = look.count { answer($0, .look) == nil } + waiting.values.reduce(0) { $0 + $1.count }

        let texts = Dictionary(project.texts.map { ($0.place, $0.text) }) { first, _ in first }
        let changing = Dictionary(grouping: changes, by: \.place)
        let titles = Dictionary(uniqueKeysWithValues: project.outline.all.map { ($0, chapter($0)) })
        for (group, entries) in groups {
            let asked = group == .look ? waiting.sorted { $0.key.count > $1.key.count } : []
            if entries.isEmpty, asked.isEmpty, group != .stays || changes.isEmpty { continue }
            let isUsuallyOpen = switch group {
            case .look: true
            // With nothing to decide, the places themselves are what there is to see.
            case .sure, .notes: look.isEmpty && waiting.isEmpty
            case .stays: false
            }
            let isOpen = isUsuallyOpen != draft.turned.contains(group)
            rows.append(.heading(.init(group: group, title: Self.title(group), count: entries.count + asked.reduce(0) { $0 + $1.value.count }, isOpen: isOpen)))
            guard isOpen else { continue }
            for (form, places) in asked {
                rows.append(.everyone(.init(form: form, question: "Is “\(form)” always \(reading.called(entity) { titles[$0] ?? "" })?", places: "\(places.count.formatted()) places")))
            }
            if group == .stays { rows.append(.note("Older versions of the book keep the name they have.")) }
            var last: SectionID??
            for entry in entries {
                if last != .some(entry.section) {
                    last = .some(entry.section)
                    let own = entries.filter { $0.section == entry.section }
                    rows.append(.chapter(.init(group: group, section: entry.section, title: entry.section.map { titles[$0] ?? "" } ?? "Elsewhere", places: own.map(\.id), ticked: own.count { answer($0, group) == .change })))
                }
                guard let text = texts[entry.place] else { continue }
                rows.append(.place(.init(
                    group: group, id: entry.id, sentence: FoundSentence(around: entry.range, in: text, (changing[entry.place] ?? []).map { ($0.range, $0.new ?? "") }),
                    spot: Self.spot(entry.place), reason: group == .look || group == .stays ? Self.reason(entry, old, in: reading) : nil,
                    answer: answer(entry, group), canChange: entry.new != nil
                )))
            }
        }
        if count > 0 { button = "Change \(count.formatted())" } else if open == 0, !own.isEmpty { button = "Change card" }
        if groups.allSatisfy({ $0.1.isEmpty }), waiting.isEmpty {
            rows = []
            nothing = own.isEmpty ? "“\(old)” isn’t anywhere in this project." : "“\(old)” isn’t in the text of the book, so only the card gets the new name."
        }
        if open > 0 { remark = open == 1 ? "1 place waits for you. Until then it stays as it is." : "\(open.formatted()) places wait for you. Until then they stay as they are." }
    }

    public var canChange: Bool { count > 0 || open == 0 && !changes.isEmpty }

    // MARK: Words

    private static func isOnlyLikely(_ entry: RenamePlan.Entry) -> Bool {
        entry.new != nil && entry.reasons.allSatisfy { if case .memory = $0 { true } else { false } }
    }

    static func title(_ group: RenameDraft.Group) -> String {
        switch group {
        case .look: "To check"
        case .sure: "Sure"
        case .notes: "Your notes"
        case .stays: "Stays as it is"
        }
    }

    static func spot(_ place: TextPlace) -> String? {
        switch place {
        case .block: nil
        case .projectTitle: "Title of the book"
        case .sectionTitle: "Title"
        case .sceneTitle: "Scene title"
        case .sectionNote, .sceneNote: "Note"
        case .itemNote: "Note on a card"
        case .pictureDescription: "Description of a picture"
        case .worldName: "Name of a world"
        case .itemName, .itemOtherName: "Name on a card"
        case .decisionName: "One of your answers"
        }
    }

    /// The one reason that says most.
    static func reason(_ entry: RenamePlan.Entry, _ name: String, in reading: BookReading) -> String? {
        entry.reasons.compactMap { words($0, name, reading) }.min { $0.rank < $1.rank }?.words
    }

    private static func words(_ reason: RenamePlan.Reason, _ own: String, _ reading: BookReading) -> (rank: Int, words: String)? {
        func name(_ id: ItemID) -> String? { reading.entity(id)?.label }
        return switch reason {
        case .author, .itsOwnName, .notRead: nil
        case .memory: (9, "Probably \(own)")
        case .notInMemory: (8, "Not clear who is meant")
        case .sharedWith(let others): (0, others.compactMap(name).first.map { "\($0) has this name too" } ?? "Somebody else has this name too")
        case .family: (1, "The whole family")
        case .afterInitial: (1, "With an initial before it")
        case .afterTitle: (1, "With a title before it")
        case .notAsked: (1, "Another name of theirs")
        case .mayBeAPlace: (2, "May be a place")
        case .mayBeAPerson: (2, "May be a person")
        case .mayBeASaying: (1, "May be a saying")
        case .afterArticle: (3, "May not be a name here")
        case .mayBeAThing: (1, "May be a ship or another thing")
        case .mayBeAnother: (1, "May be somebody else")
        case .beforeANoun: (3, "May belong to the word after it")
        case .besideAName: (2, "May be part of a longer name")
        case .hyphenated: (4, "Joined to another word with a hyphen")
        case .joined: (4, "Joined to another word")
        case .inItalics: (4, "In italics, like the name of a ship or a book")
        case .inQuotes: (4, "In quotation marks")
        case .marksInside: (5, "Bold or italic begins inside the word")
        case .acrossALine: (5, "Goes across two lines")
        case .writtenDifferently: (5, "Written differently")
        case .mayBeAPossessive: (5, "The apostrophe may end a quotation")
        case .language, .mayHaveAnEnding: (6, "Names change their endings in this language")
        case .noWordData: (7, "This Mac can’t tell people from places in this language yet")
        case .someoneElse(let id): (0, name(id).map { "This is \($0)" } ?? "This is somebody else")
        case .partOfAnotherName(let id): (0, id.flatMap(name).map { "Part of “\($0)”" } ?? "Part of a longer name")
        case .insideAnotherWord: (0, "Inside another word")
        case .withoutCapital: (0, "The word, not the name")
        case .date: (0, "A date")
        case .kept: (0, "You keep this name")
        case .outsideTheStory: (0, "Outside the story")
        case .quoted: (0, "In a quote")
        case .anotherWorld: (0, "In another world")
        }
    }
}

extension RenamePlan.Entry {
    /// The author's own notes are no text of the book.
    var isNote: Bool {
        switch place {
        case .sectionNote, .sceneNote, .itemNote: true
        default: false
        }
    }

    /// Which of the names it is.
    func form(of name: NewName) -> String? { name.forms.filter { old == $0.old || old.hasPrefix($0.old + "'") || old.hasPrefix($0.old + "’") }.max { $0.old.count < $1.old.count }?.old }
}
