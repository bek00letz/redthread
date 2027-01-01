import ProjectModel
import StoryMemory

// Somebody the book calls by two names stands in it twice until the author says that they are one.
//
// Nothing that belongs to either of them is moved for it. It belongs to a name or to an item, and both are found under the
// one who has all the names. So whatever each of them had is theirs again when the author takes it back.

extension BookReading {
    /// Whether the author can say that these two are one. A person is no place, and a name that several have names nobody, so of
    /// those only two with the same name can be joined.
    public func canBeOne(_ id: ItemID, _ other: ItemID) -> Bool {
        guard let one = entity(id), let two = entity(other), one.id != two.id, one.world == two.world, one.isNamed, two.isNamed,
              one.kind == two.kind || one.kind == .unknown || two.kind == .unknown else { return false }
        let shared = [one, two].map { record.sharedName(of: $0.id) }
        return shared[0] == shared[1] && ![one.id, two.id].contains { $0 == shared[0]?.rest }
    }

    /// Everybody this can be the same as. First whom the app would ask about, then who is called much alike, then the others as they are in the list.
    public func others(for id: ItemID) -> [ItemID] {
        guard let one = entity(id) else { return [] }
        let asked = Set(questions.flatMap { question -> [ItemID] in
            guard case .who(let asked) = question.subject, question.about.contains(one.id) else { return [] }
            return switch asked.subject {
            case .same, .which: question.about
            case .kind, .shared, .meant, .inside: []
            }
        })
        func likeness(_ other: ItemID) -> Double {
            if asked.contains(other) { return 2 }
            let best = one.names.flatMap { name in (entity(other)?.names ?? []).map { LanguageRules.soundsAlike(name.text, $0.text) } }.max() ?? 0
            return best < 0.5 ? 0 : best
        }
        let all = order.filter { canBeOne(one.id, $0) }.enumerated().map { (id: $1, likeness: likeness($1), place: $0) }
        return all.sorted { ($1.likeness, $0.place) < ($0.likeness, $1.place) }.map(\.id)
    }
}

extension Project {
    /// Keeps what the author says about who is who, and everything that goes with it.
    mutating func keepWho(_ answer: AuthorAnswer, called name: String?, _ record: StoryRecord, ids: inout IdentityMaker) throws -> [DecisionID] {
        switch answer {
        case .same(let one, let two, let world, _): try becomeOne(one, two, in: world, record)
        case .different(let name, let other, let world): return try becomeTwo(name, other, in: world, record, ids: &ids)
        case .onlyOne, .notAName, .kind, .mention, .inside, .notInside: break
        }
        return [keep(answer, called: name, ids: &ids)]
    }

    private mutating func becomeOne(_ one: String, _ two: String, in world: WorldID, _ record: StoryRecord) throws {
        func entity(_ name: String) -> StoryEntity? {
            let all = record.entities(named: name, in: world).filter { $0.label.isSameName(as: name) }
            return all.count == 1 ? all[0] : nil
        }
        guard let one = entity(one), let two = entity(two), one.id != two.id else { return }
        // "Somebody else" was said of any two of their names. The newer word counts.
        for decision in decisions {
            guard case .different(let first, let second, world) = AuthorAnswer(decision),
                  one.isCalled(first) && two.isCalled(second) || two.isCalled(first) && one.isCalled(second) else { continue }
            removeDecision(decision.id)
        }
        // Whoever is an item of the project has a note, and pins that belong to them.
        guard let gone = item(two.id) else { return }
        if item(one.id) == nil {
            let kinds = [one.kind, two.kind, gone.foundAs == .place ? .known(.place) : .known(.person)]
            try addItem(one, as: kinds.contains(.known(.person)) && kinds.first { $0 != .unknown } != .known(.place) ? .person : .place)
        }
        try putTogether(one.id, gone)
    }

    /// One item is part of another from now on. What the author has in their head about them is one note.
    mutating func putTogether(_ one: ItemID, _ gone: StoryItem) throws {
        try updateItem(one) { $0.note = ExactString([$0.note, gone.note].filter { !$0.isEmpty }.map(\.string).joined(separator: "\n")) }
        try joinItems(one, gone.id)
    }

    /// And back. A note that was changed since stays as it is, and the one who leaves has theirs as well.
    private mutating func takeOut(_ gone: StoryItem, of one: ItemID) throws {
        try updateItem(one) { item in
            for end in ["\n" + gone.note.string, gone.note.string] where !gone.note.isEmpty && item.note.string.hasSuffix(end) && (end != gone.note.string || item.note == gone.note) {
                item.note = ExactString(String(item.note.string.dropLast(end.count)))
            }
        }
        try partItem(gone.id)
    }

    /// Somebody is two again, or the two stay two. What the author joined comes apart where it was joined: whoever came along with
    /// the one name goes along with it again.
    private mutating func becomeTwo(_ name: String, _ other: String, in world: WorldID, _ record: StoryRecord, ids: inout IdentityMaker) throws -> [DecisionID] {
        var made: [DecisionID] = []
        if let entity = record.entities(named: name, in: world).first(where: { $0.isCalled(other) }) {
            let item = item(entity.id)
            var names = Names(entity.names.map(\.text), authorAnswers, item, in: world)
            while let (near, far) = names.cut(name, from: other) {
                if !(near.isSameName(as: name) && far.isSameName(as: other)) { made.append(keep(.different(near, far, in: world), ids: &ids)) }
            }
            let here = names.reached(from: name)
            func part(_ one: StoryItem, _ isHere: Bool) throws {
                for inner in one.absorbed {
                    let isInnerHere = names.index(inner.name.string).map(here.contains) ?? isHere
                    try part(inner, isInnerHere)
                    guard isInnerHere != isHere else { continue }
                    try takeOut(inner, of: one.id)
                }
            }
            if let item { try part(item, names.index(item.name.string).map(here.contains) ?? false) }
        }
        made.append(keep(.different(name, other, in: world), ids: &ids))
        return made
    }
}

/// The names of somebody, and what holds them together: what the author joined, and a word two of them share.
private struct Names {
    private let names: [String]
    private var joined: Set<Set<Int>> = []
    private var alike: Set<Set<Int>> = []

    init(_ names: [String], _ answers: [AuthorAnswer], _ item: StoryItem?, in world: WorldID) {
        self.names = names
        func join(_ one: String, _ two: String) { if let one = index(one), let two = index(two), one != two { joined.insert([one, two]) } }
        for answer in answers { if case .same(let one, let two, world, _) = answer { join(one, two) } }
        func add(_ item: StoryItem) {
            for inner in item.absorbed {
                join(item.name.string, inner.name.string)
                add(inner)
            }
        }
        item.map(add)
        let words = names.map { Set($0.split(separator: " ")) }
        for one in names.indices { for two in names.indices where one < two && !words[one].isDisjoint(with: words[two]) { alike.insert([one, two]) } }
        alike.subtract(joined)
    }

    func index(_ name: String) -> Int? { names.firstIndex { $0 == name } ?? names.firstIndex { $0.isSameName(as: name) } }

    /// The shortest way, as the names on it.
    private func way(from one: Int, to other: Int?) -> (way: [Int], reached: Set<Int>) {
        var before: [Int: Int] = [:], reached: Set<Int> = [one], next = [one]
        while let now = next.first {
            next.removeFirst()
            for two in names.indices where !reached.contains(two) && (joined.contains([now, two]) || alike.contains([now, two])) {
                reached.insert(two)
                before[two] = now
                next.append(two)
            }
        }
        var way = other.flatMap { reached.contains($0) ? [$0] : nil } ?? []
        while let last = way.last, let earlier = before[last] { way.append(earlier) }
        return (way.reversed(), reached)
    }

    func reached(from name: String) -> Set<Int> { index(name).map { way(from: $0, to: nil).reached } ?? [] }

    /// Takes away what the author joined nearest to a name, on the way to another one. Nil if they joined nothing there.
    mutating func cut(_ name: String, from other: String) -> (near: String, far: String)? {
        guard let one = index(name), let two = index(other), one != two else { return nil }
        let way = way(from: one, to: two).way
        guard let place = way.indices.dropLast().first(where: { joined.contains([way[$0], way[$0 + 1]]) }) else { return nil }
        joined.remove([way[place], way[place + 1]])
        return (names[way[place]], names[way[place + 1]])
    }
}
