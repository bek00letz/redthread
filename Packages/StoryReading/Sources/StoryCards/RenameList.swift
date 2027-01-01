import ProjectModel
import ProjectSession
import Renaming
import StoryMemory
import StoryReading

/// What the author said so far about a new name for somebody or somewhere. Nothing of it is kept before they press the button.
public struct RenameDraft: Hashable, Sendable {
    public enum Answer: Hashable, Sendable { case change, keep }
    public enum Group: Hashable, Sendable { case look, sure, notes, nearby }

    public private(set) var item: ItemID
    /// What they were called when the book was last looked at.
    private var known: String?
    /// The new name.
    public var name = ""
    /// Their other names, where the author wrote something else than the app suggests. Empty keeps it.
    public var forms: [String: String] = [:]
    /// Spellings of which they said whether everyone written this way is this one.
    public var everyone: [String: Bool] = [:]
    /// Names somebody else has already, and whether that is the same person or place.
    public var isSame: [String: Bool] = [:]
    /// By place.
    public var answers: [RenamePlan.Entry.ID: Answer] = [:]
    /// Groups they opened or closed.
    public var turned: Set<Group> = []

    public init(_ item: ItemID) { self.item = item }

    /// Every name they have, and what it becomes.
    func newName(for entity: StoryEntity, in record: StoryRecord) -> NewName {
        var new = NewName(for: entity, in: record, to: name)
        for index in new.forms.indices where new.forms[index].role != .full {
            let form = new.forms[index]
            if let own = forms[form.old] { new.forms[index] = NameForm(form.role, form.old, to: own) }
        }
        return new
    }

    /// Whether the author said that everyone with this name is this one. If every "Marta" is, so is every "Marta Vance".
    func isEvery(_ form: String) -> Bool { everyone.contains { $0.value && $0.key.isPart(of: form) } }

    /// Nil as long as there is no new name, or there is nobody by that identity any more.
    func plan(in reading: BookReading, project: Project, _ renamer: Renamer = Renamer()) -> RenamePlan? {
        guard name.contains(where: { !$0.isWhitespace }), let entity = reading.entity(item) else { return nil }
        let new = newName(for: entity, in: reading.record)
        // Also those they weren't asked about yet. The list holds back what is sure for nothing else.
        let settled = new.forms.map(\.old).filter { everyone[$0] != false }
        return renamer.plan(new, in: project, record: reading.record, settled: Set(settled))
    }

    /// Whoever got another name while the list was open, or right before, may be known by another identity in the next reading.
    /// They are found by the name they had last, by the same rule as everybody the author keeps something about.
    public mutating func follow(in reading: BookReading) {
        if let known, let now = reading.found(item, called: known) { item = now }
        if let entity = reading.entity(item) { known = entity.label }
    }

    /// What the author changed in an earlier copy is about whoever was found since.
    public mutating func keepWho(of other: RenameDraft) { (item, known) = (other.item, other.known) }

    /// Whether the same plan answers both. What they said about single places doesn't change it.
    func asksTheSame(as other: RenameDraft) -> Bool {
        func refused(_ draft: RenameDraft) -> Set<String> { Set(draft.everyone.filter { !$0.value }.keys) }
        return item == other.item && name == other.name && forms == other.forms && refused(self) == refused(other)
    }

    /// The author wrote on while the list was open. An answer holds where the sentence still reads the same.
    public mutating func follow(from old: Project, to new: Project) {
        guard !answers.isEmpty, old != new else { return }
        let wanted = Set(answers.keys.map(\.place))
        func texts(_ project: Project) -> [TextPlace: ExactString] {
            Dictionary(project.texts.filter { wanted.contains($0.place) }.map { ($0.place, $0.text) }) { first, _ in first }
        }
        let was = texts(old), now = texts(new)
        answers = Dictionary(answers.compactMap { id, answer in
            guard let was = was[id.place], let now = now[id.place], let from = Self.follow(id.from, was, now) else { return nil }
            return (.init(place: id.place, from: from), answer)
        }) { first, _ in first }
    }

    private static func follow(_ at: Int, _ old: ExactString, _ new: ExactString) -> Int? {
        if old == new { return at }
        let was = Array(old.string.utf16), now = Array(new.string.utf16)
        let head = zip(was, now).prefix { $0 == $1 }.count
        let tail = min(zip(was.reversed(), now.reversed()).prefix { $0 == $1 }.count, min(was.count, now.count) - head)
        guard at < was.count, at < head || at >= was.count - tail else { return nil }
        let to = at < head ? at : at + now.count - was.count
        func sentence(_ at: Int, _ text: ExactString) -> String {
            let found = FoundSentence(around: at..<at + 1, in: text)
            return found.before + found.words + found.after
        }
        return sentence(at, old) == sentence(to, new) ? to : nil
    }
}

extension String {
    /// "Marta" is part of "Marta Vance".
    fileprivate func isPart(of other: String) -> Bool { Set(split(whereSeparator: \.isWhitespace)).isSubset(of: Set(other.split(whereSeparator: \.isWhitespace))) }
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

    /// Somebody has the new name already.
    public struct Taken: Hashable, Sendable {
        public var name: String
        public var question: String
        public var answer: Bool?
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
        public var section: SectionID?
        /// How long the words are in the text as it is now.
        public var length: Int
        public var sentence: FoundSentence
        /// "Title", where it isn't in the text.
        public var spot: String?
        /// Why the author has to look at it.
        public var reason: String?
        /// Nil as long as they haven't said anything about one that only they can decide.
        public var answer: RenameDraft.Answer?
        /// Without new words there is nothing to change it to.
        public var canChange: Bool
    }

    public enum Row: Hashable, Sendable, Identifiable {
        case heading(Heading), taken(Taken), everyone(Everyone), chapter(Chapter), place(Place)
        /// A small line below the others, such as what stays as it is.
        case note(String)

        public enum ID: Hashable, Sendable {
            case heading(RenameDraft.Group), taken(String), everyone(String), chapter(RenameDraft.Group, SectionID?), place(RenameDraft.Group, RenamePlan.Entry.ID), note(String)
        }

        public var id: ID {
            switch self {
            case .heading(let one): .heading(one.group)
            case .taken(let one): .taken(one.name)
            case .everyone(let one): .everyone(one.form)
            case .chapter(let one): .chapter(one.group, one.section)
            case .place(let one): .place(one.group, one.id)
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
    public let oldName: String
    /// Empty as long as there is none.
    public private(set) var newName = ""
    /// Said in the place of the list.
    public private(set) var nothing: String?
    /// Said beside the button.
    public private(set) var remark: String?
    public private(set) var button = "Change everywhere"
    /// Nothing is left that has to be said before anything can change.
    public private(set) var canChange = false
    private let draft: RenameDraft
    private let plan: RenamePlan?
    private let project: Project
    private let world: WorldID?
    /// The names somebody has, and whoever has the new one already.
    private var others: [StoryEntity] = [], taken: StoryEntity?
    /// The sentences that change or wait, and how often each comes. For `hasNews`.
    private var seen: [String: Int] = [:]

    /// Finds the places first, unless an earlier list of the same project has them. In a long book that takes a moment.
    public init(_ draft: RenameDraft, after earlier: RenameList?, in reading: BookReading, project: Project, chapter: (SectionID) -> String) {
        let known = earlier.flatMap { $0.plan != nil && $0.draft.asksTheSame(as: draft) && $0.project == project ? $0.plan : nil }
        self.init(draft, known ?? draft.plan(in: reading, project: project), in: reading, project: project, chapter: chapter)
    }

    /// - Parameter chapter: what a section is called.
    init(_ draft: RenameDraft, _ plan: RenamePlan?, in reading: BookReading, project: Project, chapter: (SectionID) -> String) {
        let entity = reading.entity(draft.item), old = entity?.label ?? ""
        title = "Rename \(old)"
        oldName = old
        (self.draft, self.plan, self.project, world) = (draft, plan, project, entity?.world)
        guard let entity, let plan else {
            nothing = "Type the new name. Every place is shown here before anything changes."
            return
        }
        others = reading.record.entities.filter { $0.id != entity.id && $0.world == entity.world && $0.isNamed }
        forms = plan.name.forms.filter { $0.role != .full }.map { Form(old: $0.old, new: $0.new ?? "") }
        let order = Dictionary(project.texts.enumerated().map { ($1.place, $0) }) { first, _ in first }
        let texts = Dictionary(project.texts.map { ($0.place, $0.text) }) { first, _ in first }
        let titles = Dictionary(uniqueKeysWithValues: project.outline.all.map { ($0, chapter($0)) })
        let called = reading.called(entity) { titles[$0] ?? "" }

        // What is sure only if everyone with this name is this one waits for one answer, and isn't asked place by place.
        let isOwn = { (entry: RenamePlan.Entry) in entry.reasons == [.itsOwnName] }
        let isHeld = { (entry: RenamePlan.Entry) in entry.reasons == [.everyone] && !draft.isEvery(entry.form(of: plan.name)) }
        let own = plan.sure.filter(isOwn), sure = plan.sure.filter { !isOwn($0) && !isHeld($0) }, held = plan.sure.filter(isHeld)
        let written = Set(held.map { $0.form(of: plan.name) })
        // "Marta" also stands for "Miss Marta".
        let grouped = Dictionary(grouping: held) { entry in
            let form = entry.form(of: plan.name)
            return written.filter { $0.isPart(of: form) }.min { ($0.count, $0) < ($1.count, $1) } ?? form
        }
        let asked = grouped.filter { $0.value.count > 1 }.sorted { ($1.value.count, $0.key) < ($0.value.count, $1.key) }
        let look = (plan.look + grouped.values.filter { $0.count == 1 }.joined()).sorted {
            (order[$0.place] ?? 0, $0.range.lowerBound) < (order[$1.place] ?? 0, $1.range.lowerBound)
        }

        func answer(_ entry: RenamePlan.Entry, _ group: RenameDraft.Group) -> RenameDraft.Answer? {
            entry.new == nil ? .keep : draft.answers[entry.id] ?? (group == .look ? nil : .change)
        }
        let groups: [(group: RenameDraft.Group, entries: [RenamePlan.Entry])] = [(.look, look), (.sure, sure), (.notes, plan.ownNotes)]
        changes = own + groups.flatMap { group, entries in entries.filter { answer($0, group) == .change } }
        count = changes.count - own.count
        let waiting = asked.flatMap(\.value) + look.filter { answer($0, .look) == nil }
        open = waiting.count

        let changing = Dictionary(grouping: changes, by: \.place)
        func sentence(_ place: TextPlace, _ range: Range<Int>) -> FoundSentence? {
            texts[place].map { text in
                // A longer stretch, such as "a Marta", is shown as it is now.
                let near = (changing[place] ?? []).filter { $0.range == range || !$0.range.overlaps(range) }
                return FoundSentence(around: range, in: text, near.map { ($0.range, $0.new ?? "") })
            }
        }
        /// Chapter by chapter. What stands in none, such as the title of the book or a card, comes last.
        func add(_ group: RenameDraft.Group, _ places: [Place]) {
            let homes = places.map(\.section).uniqued()
            for home in homes.filter({ $0 != nil }) + homes.filter({ $0 == nil }) {
                let here = places.filter { $0.section == home }, title = home.map { titles[$0] ?? "" } ?? "Elsewhere"
                rows.append(.chapter(.init(group: group, section: home, title: title, places: here.map(\.id), ticked: here.count { $0.answer == .change })))
                rows += here.map { .place($0) }
            }
        }
        /// - Returns: whether what is in it is to be shown.
        func head(_ group: RenameDraft.Group, _ count: Int, isUsuallyOpen: Bool) -> Bool {
            let isOpen = isUsuallyOpen != draft.turned.contains(group)
            rows.append(.heading(.init(group: group, title: Self.title(group), count: count, isOpen: isOpen)))
            return isOpen
        }

        let new = plan.name.full?.new ?? ""
        newName = new
        taken = others.first { $0.isCalled(new) }
        if let taken, count + open + own.count > 0 {
            let thing = entity.kind == .known(.place) ? "place" : "person"
            rows.append(.taken(.init(name: new, question: "Is \(reading.called(taken) { titles[$0] ?? "" }) the same \(thing)?", answer: draft.isSame[new])))
        }
        for (group, entries) in groups {
            let asked = group == .look ? asked : []
            if entries.isEmpty, asked.isEmpty { continue }
            // With nothing to decide, the places themselves are what there is to see.
            guard head(group, entries.count + asked.reduce(0) { $0 + $1.value.count }, isUsuallyOpen: group == .look || look.isEmpty && open == 0) else { continue }
            for (form, places) in asked {
                let question = form == called ? "Is every “\(form)” this \(entity.kind == .known(.place) ? "place" : "person")?" : "Is “\(form)” always \(called)?"
                rows.append(.everyone(.init(form: form, question: question, places: "\(places.count.formatted()) places")))
            }
            add(group, entries.compactMap { entry in
                sentence(entry.place, entry.range).map {
                    Place(
                        group: group, id: entry.id, section: entry.section, length: entry.range.count, sentence: $0, spot: Self.spot(entry.place),
                        reason: group == .look ? Self.reason(entry, old, in: reading) : nil, answer: answer(entry, group), canChange: entry.new != nil
                    )
                }
            })
        }
        // What the new name breaks around it. Nothing of it changes, so there is nothing to tick.
        var met: Set<RenamePlan.Entry.ID> = []
        let near = plan.nearby.compactMap { one -> Place? in
            guard let place = one.place, let words = sentence(place, one.range) else { return nil }
            let id = RenamePlan.Entry.ID(place: place, from: one.range.lowerBound)
            guard met.insert(id).inserted else { return nil }
            return Place(
                group: .nearby, id: id, section: one.section, length: one.range.count, sentence: words, spot: Self.spot(place), reason: Self.words(one.kind), answer: nil, canChange: false
            )
        }
        let alike = plan.nearby.compactMap { one -> String? in
            guard case .similarName(let id) = one.kind, let other = reading.entity(id) else { return nil }
            return "\(other.label) has a name that is nearly the same."
        }
        if near.count + alike.count > 0, count + open > 0, head(.nearby, near.count + alike.count, isUsuallyOpen: false) {
            rows += alike.map { .note($0) }
            add(.nearby, near)
        }

        if groups.allSatisfy(\.entries.isEmpty), asked.isEmpty {
            nothing = own.isEmpty ? "“\(old)” isn’t anywhere in this project." : "“\(old)” isn’t in the text of the book, so only the card gets the new name."
            if !own.isEmpty { button = "Change card" }
        }
        let gone = project.outline.all.filter { project.sections[$0] == nil }.map { titles[$0] ?? "" }
        if gone.count == 1 { rows.append(.note("“\(gone[0])” can’t be read right now, so it keeps the name it has.")) }
        if gone.count > 1 { rows.append(.note("\(gone.count.formatted()) chapters can’t be read right now, so they keep the name they have.")) }
        // Names of theirs that get no new one. Nobody should have to find out later that they are still there.
        let kept = Dictionary(grouping: plan.kept) { $0.form(of: plan.name) }.filter { form, _ in !form.isPart(of: new) && form != form.lowercased() }
        for (form, places) in kept.sorted(by: { ($1.value.count, $0.key) < ($0.value.count, $1.key) }) {
            rows.append(.note("“\(form)” stays as it is in \(places.count == 1 ? "1 place" : "\(places.count.formatted()) places")."))
        }
        if nothing == nil { rows.append(.note("Older versions of the book keep the name they have.")) }

        let isUnsaid = taken != nil && draft.isSame[new] == nil
        canChange = !isUnsaid && (count > 0 || nothing != nil && !own.isEmpty)
        if isUnsaid, !changes.isEmpty || open > 0 {
            remark = "Somebody or somewhere has this name already. Say first whether they are the same."
        } else if open > 0 {
            remark = open == 1 ? "1 place waits for you. Until then it stays as it is." : "\(open.formatted()) places wait for you. Until then they stay as they are."
        }
        for entry in changes + waiting {
            guard let text = texts[entry.place] else { continue }
            let one = FoundSentence(around: entry.range, in: text)
            seen["\(one.before)|\(one.words)|\(one.after)|\(entry.new ?? "")", default: 0] += 1
        }
    }

    /// Whether a place changes or waits here that wasn't in the other list, so the author has not seen it.
    public func hasNews(since other: RenameList) -> Bool { seen.contains { $0.value > other.seen[$0.key] ?? 0 } }
}

extension RenameList {
    // MARK: Words

    static func title(_ group: RenameDraft.Group) -> String {
        switch group {
        case .look: "To check"
        case .sure: "Sure"
        case .notes: "Your notes"
        case .nearby: "May no longer fit"
        }
    }

    private static func words(_ kind: Nearby.Kind) -> String {
        switch kind {
        case .article: "“A” or “an” before the name"
        case .letters: "About the letters of a name"
        case .spelledOut: "The old name, spelled out"
        case .initials: "The old initials"
        case .rhyme: "The old name may rhyme here"
        case .wordplay: "The old name is also a word here"
        case .namesake: "Somebody with the same name"
        case .order: "Names in alphabetical order"
        case .alreadyWritten: "The new name is here already"
        case .sameName, .similarName: "Somebody else’s name"
        }
    }

    static func spot(_ place: TextPlace) -> String? {
        switch place {
        case .block: nil
        case .projectTitle: "Title of the book"
        case .projectAuthor: "Author of the book"
        case .sectionTitle: "Title"
        case .sceneTitle: "Scene title"
        case .sectionNote, .sceneNote: "Note"
        case .itemNote: "Note on a card"
        case .labelName: "Label"
        case .pinnedNote: "On the pinboard"
        case .pinnedThread: "On a thread"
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
        case .everyone, .memory: (9, "Probably \(own)")
        case .notInMemory: (8, "Not clear who is meant")
        case .sharedWith(let others): (0, others.compactMap(name).first.map { "\($0) has this name too" } ?? "Somebody else has this name too")
        case .authorsName: (0, "The author of the book has this name")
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
        case .quoted: (4, "In a quote")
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
        case .date: (0, "May be a date")
        case .kept: (0, "You keep this name")
        case .outsideTheStory: (0, "Outside the story")
        case .anotherWorld: (0, "In another world")
        }
    }
}

extension RenameList {
    // MARK: Changing it

    /// Changes everything the author agreed to, and keeps what they said about the names. Call it inside `ProjectSession.largeChange`.
    /// Throws, and changes nothing, if the project is no longer the one the list was made for.
    public func apply(to project: inout Project, ids: inout IdentityMaker) throws {
        guard let plan, let world, canChange else { throw RenamePlan.Failure.projectChanged }
        let isSomebodyElse = taken != nil && draft.isSame[newName] == false
        try plan.apply(changes, to: &project) { project in
            guard isSomebodyElse, let taken else { return }
            // Two with one name from now on. Only while their names still differ is it known which of them is meant where.
            let names = plan.name.forms.compactMap(\.new)
            for mention in taken.mentions where names.contains(where: mention.passage.quote.string.isSameName) && project.stillReads(mention.passage) {
                project.keep(.mention(mention.passage, is: taken.id), called: taken.label, ids: &ids)
            }
            for passage in changes.compactMap(\.passage) { project.keep(.mention(passage, is: plan.name.item), ids: &ids) }
        }
        if isSomebodyElse { return }
        // "Every Marta is this one" holds for the new name as well, unless it is part of somebody else's.
        let everyone = plan.name.forms.filter { draft.isEvery($0.old) || $0.role == .full && taken != nil }.compactMap(\.new)
        for name in everyone where !others.contains(where: { other in other.id != taken?.id && other.names.contains { name.isPart(of: $0.text) } }) {
            project.keep(.onlyOne(name, in: world), ids: &ids)
        }
    }

    /// What becomes of the words, for whoever shows some of them.
    public var wordChanges: [Project.NameChange] { plan?.changes(changes) ?? [] }

    /// What they are called afterwards, for `BookReader.expect`. A name the author keeps everywhere is not among them.
    public var newNames: NewNames? {
        guard let plan else { return nil }
        let changed = Set(changes.filter { $0.passage != nil }.map(\.old))
        let forms = plan.name.forms.sorted { $0.role == .full && $1.role != .full }.compactMap { form in
            form.new.flatMap { new in form.role == .full || changed.contains(form.old) ? (old: form.old, new: new) : nil }
        }
        return NewNames(plan.name.item, forms, wordChanges)
    }

    /// What they are called afterwards and what they were called, so that their card is found again.
    /// If the new name is somebody else's too, only the old one says who is meant.
    public var names: [String] { taken != nil && draft.isSame[newName] == false ? [oldName] : [newName, oldName] }
}

extension ProjectSession {
    /// The new name everywhere, as one undo, after saving a version. Nothing changes if the project is no longer what the list shows.
    /// - Returns: how many places in the book have changed.
    @discardableResult
    public func rename(_ list: RenameList, undoName name: String, keeping version: String) async throws -> Int {
        // A version for something that can't be done would only be in the way.
        var trial = project, ids = IdentityMaker()
        try list.apply(to: &trial, ids: &ids)
        try await largeChange(name, keeping: version) { project, ids in
            try list.apply(to: &project, ids: &ids)
            return nil
        }
        await flush()
        return list.count
    }
}

extension RenamePlan.Entry {
    /// Which of the names it is.
    func form(of name: NewName) -> String {
        // "Marta’s", and "MARTA" in a heading.
        let written = old.lowercased()
        return name.forms.map(\.old).filter { form in
            written == form.lowercased() || ["'", "’"].contains { written.hasPrefix(form.lowercased() + $0) }
        }.max { $0.count < $1.count } ?? old
    }
}
