import BoardSurface
import CoreGraphics
import StoryFacts
import StoryReading

/// Where everybody would stand if nobody had moved anybody.
///
/// A family hangs down from its oldest: whoever is married stands beside them, and their children below and to the right, each
/// with their own. So a line never has to cross a card, however many there are. Friends and the like stand beside whom they have
/// to do with. Whoever has no tie at all stands apart below, those who appear most often first.
struct PeopleLayout {
    /// What two people are to each other, as far as it decides where they stand.
    struct Link: Equatable {
        var one: OnBoard, two: OnBoard
        var relation: Relation
    }

    /// Between two rows a word fits that found no room on its line.
    static let size = BoardCard.sizeWithoutKind, across: CGFloat = 116, down: CGFloat = 42, apart: CGFloat = 80
    /// Between those without a tie, where no line has to pass.
    static let close: CGFloat = 24

    private(set) var places: [OnBoard: CGPoint] = [:]
    /// Those who have to do with each other, over any number of others. The ones without a tie are in none.
    private(set) var groups: [[OnBoard]] = []
    /// In the order they stand in.
    private(set) var alone: [OnBoard] = []

    /// - Parameter people: who appears most often first.
    init(_ people: [OnBoard], _ links: [Link]) {
        let tree = Families(people, links), size = Self.size
        var blocks: [(ids: [Int], places: [Int: CGPoint], size: CGSize)] = []
        for cluster in tree.clusters {
            let places = tree.stand(cluster)
            let right = places.values.map(\.x).max()! + size.width, bottom = places.values.map(\.y).max()! + size.height
            blocks.append((cluster, places, CGSize(width: right, height: bottom)))
        }
        // In rows, about as wide as a window is to its height.
        let area = blocks.reduce(0) { $0 + ($1.size.width + Self.apart) * ($1.size.height + Self.apart) }
        let most = max(blocks.map(\.size.width).max() ?? 0, (area * 1.6).squareRoot())
        var x: CGFloat = 0, y: CGFloat = 0, high: CGFloat = 0
        for block in blocks {
            if x > 0, x + block.size.width > most { (x, y, high) = (0, y + high + Self.apart, 0) }
            for (id, place) in block.places { places[people[id]] = CGPoint(x: x + place.x, y: y + place.y) }
            groups.append(block.ids.map { people[$0] })
            x += block.size.width + Self.apart
            high = max(high, block.size.height)
        }
        alone = tree.alone.map { people[$0] }
        let top = blocks.isEmpty ? 0 : y + high + Self.apart, columns = Self.columns(alone.count)
        for (index, id) in alone.enumerated() { places[id] = Self.cell(index, columns, from: CGPoint(x: 0, y: top)) }
    }

    /// As many beside each other as make a block of the shape of a window, so that all of them can be seen at once as large as possible.
    static func columns(_ count: Int) -> Int { max(min(count, 5), Int((Double(count) * 0.72).squareRoot().rounded(.up))) }

    static func cell(_ index: Int, _ columns: Int, from: CGPoint) -> CGPoint {
        CGPoint(x: from.x + CGFloat(index % columns) * (size.width + close), y: from.y + CGFloat(index / columns) * (size.height + close))
    }
}

/// Who belongs together, and how each family stands. People are numbers here: the order they came in.
private struct Families {
    private(set) var clusters: [[Int]] = []
    private(set) var alone: [Int] = []
    private var parents: [[Int]], children: [[Int]], partners: [[Int]], siblings: [[Int]], others: [[Int]]

    init(_ people: [OnBoard], _ links: [PeopleLayout.Link]) {
        let number = Dictionary(zip(people, people.indices), uniquingKeysWith: { first, _ in first }), none = people.map { _ in [Int]() }
        (parents, children, partners, siblings, others) = (none, none, none, none, none)
        for link in links {
            guard let one = number[link.one], let two = number[link.two], one != two else { continue }
            switch link.relation {
            case .parent:
                children[one].append(two)
                parents[two].append(one)
            case .married, .engaged:
                partners[one].append(two)
                partners[two].append(one)
            case .siblings:
                siblings[one].append(two)
                siblings[two].append(one)
            default:
                others[one].append(two)
                others[two].append(one)
            }
        }
        // Whoever has a child together stands together, whatever else the book says of them.
        for child in people.indices where parents[child].count > 1 {
            for one in parents[child] { for two in parents[child] where one != two && !partners[one].contains(two) { partners[one].append(two) } }
        }
        func sorted(_ all: [[Int]]) -> [[Int]] { all.map { Array(Set($0)).sorted() } }
        (parents, children, partners, siblings, others) = (sorted(parents), sorted(children), sorted(partners), sorted(siblings), sorted(others))

        var seen: Set<Int> = []
        for id in people.indices where !seen.contains(id) {
            let all = reach(from: id) { family($0) + others[$0] }
            seen.formUnion(all)
            if all.count == 1 { alone.append(id) } else { clusters.append(all.sorted()) }
        }
    }

    private func family(_ id: Int) -> [Int] { parents[id] + children[id] + partners[id] + siblings[id] }

    private func reach(from id: Int, _ next: (Int) -> [Int]) -> [Int] {
        var all = [id], seen: Set<Int> = [id], at = 0
        while at < all.count {
            for one in next(all[at]) where seen.insert(one).inserted { all.append(one) }
            at += 1
        }
        return all
    }

    /// How many generations hang from somebody. Nobody is counted twice, so a book in which two are each other's father ends too.
    private func depth(_ id: Int, _ seen: Set<Int> = []) -> Int {
        seen.contains(id) || seen.count > 40 ? 0 : 1 + (children[id].map { depth($0, seen.union([id])) }.max() ?? 0)
    }

    // MARK: One family

    private struct Standing {
        var at: [Int: CGPoint] = [:], y: CGFloat = 0
    }

    private static let row = PeopleLayout.size.height + PeopleLayout.down, column = PeopleLayout.size.width + PeopleLayout.across

    /// Puts somebody there, whoever they are married to beside them, and below them their children, each with their own.
    private func put(_ id: Int, _ x: CGFloat, _ all: inout Standing) {
        guard all.at[id] == nil else { return }
        // Married or not, the first one stands in the same row, and each further one below the children of the one before.
        let beside = partners[id].filter { all.at[$0] == nil && $0 != id }, right = x + Self.column
        all.at[id] = CGPoint(x: x, y: all.y)
        if beside.isEmpty { all.y += Self.row }
        // Before their children, who may be somebody's partner too.
        for partner in beside where all.at[partner] == nil {
            all.at[partner] = CGPoint(x: right, y: all.y)
            all.y += Self.row
            for child in children[id] where children[partner].contains(child) { put(child, right, &all) }
        }
        let below = beside.isEmpty ? x + PeopleLayout.size.width / 2 + 40 : right
        for child in children[id] { put(child, below, &all) }
        // Brothers and sisters of whom nobody knows the parents hang from each other.
        for sibling in reach(from: id, { siblings[$0] }).dropFirst() where parents[sibling].isEmpty { put(sibling, x, &all) }
    }

    private func isLonely(_ id: Int) -> Bool { parents[id].isEmpty && children[id].isEmpty && partners[id].isEmpty }

    /// One family, from its oldest down.
    private func stand(family ids: [Int]) -> Standing {
        var all = Standing()
        let depths = Dictionary(uniqueKeysWithValues: ids.map { ($0, depth($0)) })
        func isBefore(_ one: Int, _ two: Int) -> Bool { (depths[one]!, children[one].count + partners[one].count, -one) > (depths[two]!, children[two].count + partners[two].count, -two) }
        let oldest = ids.filter { parents[$0].isEmpty }.sorted(by: isBefore)
        // If everybody is somebody's child, two contradict each other. Then it begins with whoever appears most.
        for id in oldest + ids where all.at[id] == nil {
            // A few brothers and sisters without a family of their own stand to the left, in one row with whoever has one.
            let beside = reach(from: id) { siblings[$0] }.dropFirst().filter { all.at[$0] == nil && isLonely($0) }
            let isRow = parents[id].isEmpty && (1...3).contains(beside.count) && beside.count == reach(from: id) { siblings[$0] }.count - 1
            if isRow { for (index, sibling) in beside.enumerated() { all.at[sibling] = CGPoint(x: CGFloat(index) * Self.column, y: all.y) } }
            put(id, isRow ? CGFloat(beside.count) * Self.column : 0, &all)
            all.y += PeopleLayout.down
        }
        all.y -= PeopleLayout.down
        return all
    }

    // MARK: Everybody who has to do with each other

    func stand(_ cluster: [Int]) -> [Int: CGPoint] {
        var families: [[Int]] = [], seen: Set<Int> = []
        for id in cluster where !seen.contains(id) {
            let all = reach(from: id, family)
            seen.formUnion(all)
            families.append(all.sorted())
        }
        // The largest first, and the others below it. Whoever has no family stands beside those they have to do with.
        var at: [Int: CGPoint] = [:], y: CGFloat = 0
        for family in families.filter({ $0.count > 1 }).sorted(by: { $0.count > $1.count }) {
            let own = stand(family: family)
            for (id, place) in own.at { at[id] = CGPoint(x: place.x, y: place.y + y) }
            y += own.y + PeopleLayout.apart - PeopleLayout.down
        }
        var left = families.filter { $0.count == 1 }.map { $0[0] }
        if at.isEmpty, let first = left.max(by: { (others[$0].count, -$0) < (others[$1].count, -$1) }) {
            at[first] = .zero
            left.removeAll { $0 == first }
        }
        while !left.isEmpty {
            let first = at.values.map(\.x).min()!, last = at.values.map(\.x).max()!
            let all = left.compactMap { id -> (id: Int, y: CGFloat, isLeft: Bool)? in
                let near = others[id].compactMap { at[$0] }, count = CGFloat(near.count)
                // On the side they are nearer to, so that the lines don't go through the family.
                return near.isEmpty ? nil : (id, near.map(\.y).reduce(0, +) / count, near.map(\.x).reduce(0, +) / count < (first + last) / 2)
            }.sorted { ($0.y, $0.id) < ($1.y, $1.id) }
            guard let side = all.first?.isLeft else { break }
            let next = all.filter { $0.isLeft == side }
            // No longer than what stands there already, or than is wide: the many servants of one king go in more than one column.
            let bottom = at.values.map(\.y).max()!, rows = max(Int(bottom / Self.row) + 1, Int((Double(next.count) * 2).squareRoot().rounded(.up)))
            for part in stride(from: 0, to: next.count, by: rows) {
                let x = side ? at.values.map(\.x).min()! - Self.column : at.values.map(\.x).max()! + Self.column, some = next[part..<min(part + rows, next.count)]
                var least: CGFloat = 0
                for (index, one) in some.enumerated() {
                    // Beside them, unless there would be no room for those who come after.
                    let latest = CGFloat(rows - some.count + index) * Self.row
                    let place = max(least, min(one.y, latest))
                    at[one.id] = CGPoint(x: x, y: place)
                    least = place + Self.row
                }
            }
            left.removeAll { at[$0] != nil }
        }
        let start = at.values.map(\.x).min() ?? 0
        return at.mapValues { CGPoint(x: $0.x - start, y: $0.y) }
    }
}
