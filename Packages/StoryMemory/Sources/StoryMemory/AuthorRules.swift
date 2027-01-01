import Foundation
import ProjectModel

/// Everything the author has settled in one world: the project's own items, and the answers given.
struct AuthorRules: Sendable {
    struct Item: Sendable {
        var id: ItemID
        var kind: EntityKind
        var names: [String]
        var within: ItemID?
    }

    struct Pair: Hashable, Sendable {
        var first: String, second: String
        /// The order of the two makes no difference.
        init(_ one: String, _ two: String) { (first, second) = one < two ? (one, two) : (two, one) }
    }

    private(set) var items: [Item] = []
    /// Which items use a name. Two of them share it.
    private(set) var owners: [String: [Int]] = [:]
    private(set) var same: [Pair] = []
    /// The name they go by of two that the author made one, oldest first.
    private(set) var headings: [(name: String, pair: Pair)] = []
    private(set) var different: Set<Pair> = []
    private(set) var onlyOne: Set<String> = []
    /// Pairs from an answer, not from an item. They speak of every mention of both names.
    private var answered: Set<Pair> = []
    private(set) var notNames: Set<String> = []
    private(set) var kinds: [String: EntityKind] = [:]
    /// Inner and outer place, and whether the one is inside the other.
    private(set) var inside: [[String]: Bool] = [:]
    /// Every name the author used, to be looked for even if no model suggests it.
    private(set) var names: [String] = []

    init(project: Project, world: WorldID, answers: [AuthorAnswer]) {
        let apart = project.toldApart
        for item in project.items where item.world == world {
            guard let kind = Self.kind(of: item, in: project) else { continue }
            var keys: [String] = []
            for name in Self.names(of: item) {
                if let key = note(name), !keys.contains(key) { keys.append(key) }
            }
            guard !keys.isEmpty else { continue }
            for key in keys {
                // Only at the places the author showed is this one meant. The name alone is still the other one's.
                if !apart.contains(item.id) { owners[key, default: []].append(items.count) }
                kinds[key] = kind
            }
            for key in keys.dropFirst() { same.append(Pair(keys[0], key)) }
            items.append(Item(id: item.id, kind: kind, names: keys, within: item.within.flatMap { project.item($0)?.id }))
        }
        for answer in answers {
            switch answer {
            case .same(let one, let two, in: world, let firstStays):
                guard let one = note(one), let two = note(two), one != two else { continue }
                different.remove(Pair(one, two))
                answered.insert(Pair(one, two))
                same.append(Pair(one, two))
                headings.removeAll { $0.pair == Pair(one, two) }
                if firstStays { headings.append((one, Pair(one, two))) }
            case .different(let one, let two, in: world):
                guard let one = note(one), let two = note(two), one != two else { continue }
                same.removeAll { $0 == Pair(one, two) }
                headings.removeAll { $0.pair == Pair(one, two) }
                answered.remove(Pair(one, two))
                different.insert(Pair(one, two))
            case .onlyOne(let name, in: world):
                if let key = note(name) { onlyOne.insert(key) }
            case .notAName(let name, in: world):
                if let key = Form(written: name)?.key { notNames.insert(key) }
            case .kind(let name, let kind, in: world):
                guard let key = note(name) else { continue }
                kinds[key] = kind
            case .inside(let inner, let outer, in: world):
                if let inner = note(inner), let outer = note(outer) { inside[[inner, outer]] = true }
            case .notInside(let inner, let outer, in: world):
                if let inner = note(inner), let outer = note(outer) { inside[[inner, outer]] = false }
            default: continue
            }
        }
        names.removeAll(where: notNames.contains)
    }

    /// Remembers a name the author used, and that it is one.
    private mutating func note(_ name: String) -> String? {
        guard let key = Form(written: name)?.key else { return nil }
        if !names.contains(key) { names.append(key) }
        notNames.remove(key)
        return key
    }

    /// Whether the author said anything about this name.
    func knows(_ name: String) -> Bool { names.contains(name) || notNames.contains(name) }

    /// What the author said about "Wardens" was said about "the Wardens of the North", if it was only ever written there. An
    /// answer about the longer name itself comes first.
    /// - Parameter isOnly: no other name begins like this one, so they are the same and not only of one kind.
    mutating func carry(_ short: String, to longer: String, isOnly: Bool) {
        guard !knows(longer) else { return }
        if notNames.contains(short) { notNames.insert(longer); return }
        kinds[longer] = kinds[short]
        guard isOnly, !different.contains(Pair(short, longer)) else { return }
        names.append(longer)
        same.append(Pair(short, longer))
        owners[longer] = owners[short]
        for index in items.indices where items[index].names.contains(short) { items[index].names.append(longer) }
        if onlyOne.contains(short) { onlyOne.insert(longer) }
    }

    private static func names(of item: StoryItem) -> [String] {
        [item.name.string] + item.otherNames.map(\.text.string) + item.absorbed.flatMap(names)
    }

    private static func kind(of item: StoryItem, in project: Project) -> EntityKind? {
        if let kind = project.kind(of: .item(item.id)) {
            func rule(_ finding: Finding) -> KindID? {
                project.findingRules.first { $0.finding == finding }.flatMap { project.kind($0.kind)?.id }
            }
            if kind.id == rule(.person) { return .person }
            if kind.id == rule(.place) { return .place }
        }
        switch item.foundAs {
        case .some(.person): return .person
        case .some(.place): return .place
        default: return nil
        }
    }

    /// Whether nothing the author said keeps these two names apart.
    func allows(_ one: String, _ two: String) -> Bool {
        if different.contains(Pair(one, two)) { return false }
        guard let first = owners[one], let second = owners[two] else { return true }
        return !Set(first).isDisjoint(with: second)
    }

    /// Whether an answer covers every mention of a name that does not look like something else.
    func settles(_ name: String) -> Bool {
        onlyOne.contains(name) || answered.contains { $0.first == name || $0.second == name }
    }

    func saysSame(_ one: String, _ two: String) -> Bool { same.contains(Pair(one, two)) }

    /// Several items have this name, so the words alone do not say which one is meant.
    func isShared(_ name: String) -> Bool { (owners[name]?.count ?? 0) > 1 }
}
