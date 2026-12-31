import BoardSurface
import CoreGraphics
import Foundation
import ProjectModel
import StoryFacts
import StoryReading

/// The lines between people, for where they stand now, wherever that is.
struct PeopleLines {
    private(set) var threads: [BoardThread] = []
    /// What each of them stands for. The line from two parents to their child is one.
    private(set) var lines: [BoardID: [PeopleCast.Line]] = [:]

    private static let room: CGFloat = 24

    init(_ all: [PeopleCast.Line], _ places: [OnBoard: CGPoint]) {
        func frame(_ id: OnBoard) -> CGRect? { places[id].map { CGRect(origin: $0, size: PeopleLayout.size) } }
        let shown = all.filter { places[$0.one] != nil && places[$0.two] != nil }
        var parents: [OnBoard: [PeopleCast.Line]] = [:], couples: [Set<OnBoard>: PeopleCast.Line] = [:]
        for line in shown {
            if line.relation == .parent { parents[line.two, default: []].append(line) }
            if [.married, .engaged].contains(line.relation) { couples[[line.one, line.two]] = line }
        }
        /// The two a child hangs from, if it is two. Of three, the book contradicts itself, and each has a line.
        func pair(_ child: OnBoard) -> Set<OnBoard>? { parents[child].flatMap { $0.count == 2 ? Set($0.map(\.one)) : nil } }
        let withChildren = Set(shown.filter { $0.relation == .parent }.compactMap { pair($0.two) })

        // Whoever is married, or has a child together.
        var middles: [Set<OnBoard>: CGPoint] = [:]
        let unmarried = withChildren.filter { couples[$0] == nil }.sorted { Self.name($0) < Self.name($1) }
        for pair in shown.filter({ [.married, .engaged].contains($0.relation) }).map({ Set([$0.one, $0.two]) }) + unmarried {
            let sorted = pair.sorted { (places[$0]!.x, places[$0]!.y, Self.name($0)) < (places[$1]!.x, places[$1]!.y, Self.name($1)) }
            let left = sorted[0], right = sorted[1], a = frame(left)!, b = frame(right)!, line = couples[pair]
            let (from, to, shape, middle) = Self.couple(a, b)
            middles[pair] = middle
            let children = withChildren.contains(pair), id = Self.id(of: pair)
            // With children below it, the ring they hang from says enough.
            let isPlain = children && line?.relation == .married && line?.isOpenQuestion == false && line?.ties.count == 1
            threads.append(BoardThread(
                id, from: .thing(Self.id(left), side: from), to: .thing(Self.id(right), side: to), shape: shape, style: .family,
                label: line.map { isPlain ? nil : $0.label } ?? nil, keepsWords: true, name: line?.sentences.joined(separator: ". ") ?? "Parents of the same child"
            ))
            lines[id] = line.map { [$0] } ?? shown.filter { $0.relation == .parent && self.isPair(pair, of: $0.two, parents) }
        }

        // Children, each once.
        var done: Set<OnBoard> = []
        for line in shown where line.relation == .parent {
            let child = line.two, end = frame(child)!
            if let pair = pair(child), let middle = middles[pair] {
                guard done.insert(child).inserted, let both = parents[child] else { continue }
                let id = Self.id(of: child, below: pair), two = pair.sorted { Self.name($0) < Self.name($1) }
                let (_, side, shape) = Self.hang(from: middle, end)
                threads.append(BoardThread(
                    id, from: .knot(in: Self.id(of: pair), between: Self.id(two[0]), Self.id(two[1])), to: .thing(Self.id(child), side: side), shape: shape, style: .family,
                    label: both.first(where: \.isOpenQuestion)?.label, keepsWords: true, name: both.flatMap(\.sentences).uniqued().joined(separator: ". ")
                ))
                lines[id] = both
            } else {
                let start = frame(line.one)!, id = Self.id(of: line)
                let (from, side, shape) = Self.hang(from: CGPoint(x: start.midX, y: start.maxY), end)
                threads.append(BoardThread(
                    id, from: .thing(Self.id(line.one), side: from), to: .thing(Self.id(child), side: side), shape: shape, style: .family,
                    // Down and across it is clear who hangs from whom.
                    label: line.isOpenQuestion || shape != .angled || line.ties.count > 1 ? line.label : nil, keepsWords: true, name: line.sentences.joined(separator: ". ")
                ))
                lines[id] = [line]
            }
        }

        // Brothers and sisters. With the same parents the tree says it, and of five sisters each hangs from the next.
        var group: [OnBoard: OnBoard] = [:]
        func first(_ id: OnBoard) -> OnBoard {
            var id = id
            while let next = group[id] { id = next }
            return id
        }
        /// - Returns: whether they weren't together yet.
        func join(_ one: OnBoard, _ two: OnBoard) -> Bool {
            let one = first(one), two = first(two)
            if one != two { group[two] = one }
            return one != two
        }
        for line in shown where line.relation == .parent { for other in shown where other.relation == .parent && other.one == line.one { _ = join(line.two, other.two) } }
        func far(_ line: PeopleCast.Line) -> CGFloat { hypot(places[line.one]!.x - places[line.two]!.x, places[line.one]!.y - places[line.two]!.y) }
        for line in shown.filter({ $0.relation == .siblings }).sorted(by: { (far($0), Self.id(of: $0).name) < (far($1), Self.id(of: $1).name) }) {
            guard join(line.one, line.two) || line.isOpenQuestion || line.ties.count > 1 else { continue }
            let a = frame(line.one)!, b = frame(line.two)!, id = Self.id(of: line)
            var ends: (BoardSide?, BoardSide?, BoardThread.Shape) = (nil, nil, .curved)
            if abs(a.midY - b.midY) < 1 { ends = (nil, nil, .straight) } else if abs(a.minX - b.minX) < 1 { ends = (.left, .left, .angled) }
            threads.append(BoardThread(
                id, from: .thing(Self.id(line.one), side: ends.0), to: .thing(Self.id(line.two), side: ends.1), shape: ends.2, style: .family, label: line.label,
                keepsWords: true, name: line.sentences.joined(separator: ". ")
            ))
            lines[id] = [line]
        }

        for line in shown where ![.parent, .married, .engaged, .siblings].contains(line.relation) {
            let id = Self.id(of: line)
            threads.append(BoardThread(
                id, from: .thing(Self.id(line.one)), to: .thing(Self.id(line.two)), shape: .curved, style: line.relation.isFamily ? .family : .tie, label: line.label,
                keepsWords: true, name: line.sentences.joined(separator: ". ")
            ))
            lines[id] = [line]
        }
    }

    private func isPair(_ pair: Set<OnBoard>, of child: OnBoard, _ parents: [OnBoard: [PeopleCast.Line]]) -> Bool { Set((parents[child] ?? []).map(\.one)) == pair }

    // MARK: How a line goes

    /// - Returns: the sides it leaves and reaches, its shape, and about where children hang from it.
    private static func couple(_ a: CGRect, _ b: CGRect) -> (BoardSide?, BoardSide?, BoardThread.Shape, CGPoint) {
        guard b.minX - a.maxX >= room else { return (nil, nil, .curved, CGPoint(x: (a.midX + b.midX) / 2, y: (a.midY + b.midY) / 2)) }
        if b.midY > a.maxY + room { return (.bottom, .left, .angled, CGPoint(x: b.minX - 46, y: b.midY)) }
        if b.midY < a.minY - room { return (.top, .left, .angled, CGPoint(x: b.minX - 46, y: b.midY)) }
        return (.right, .left, .straight, CGPoint(x: (a.maxX + b.minX) / 2, y: (a.midY + b.midY) / 2))
    }

    private static func hang(from start: CGPoint, _ end: CGRect) -> (BoardSide?, BoardSide?, BoardThread.Shape) {
        if end.minX > start.x + 8, end.midY > start.y + 8 { return (.bottom, .left, .angled) }
        if end.minY > start.y + room { return (.bottom, .top, .angled) }
        return (nil, nil, .curved)
    }

    // MARK: Names

    private static func name(_ id: OnBoard) -> String { "\(id.person.uuid.uuidString)\(id.relative.map { " \($0)" } ?? "")" }
    static func id(_ id: OnBoard) -> BoardID { BoardID(name(id)) }
    private static func id(of pair: Set<OnBoard>) -> BoardID { BoardID(pair.map(name).sorted().joined(separator: " & ")) }
    private static func id(of line: PeopleCast.Line) -> BoardID { id(of: [line.one, line.two]) }
    private static func name(_ pair: Set<OnBoard>) -> String { id(of: pair).name }
    private static func id(of child: OnBoard, below pair: Set<OnBoard>) -> BoardID { BoardID("\(name(pair)) \(name(child))") }

    /// The name of the same one, two or three of them, with the identities they have now.
    static func id(_ old: BoardID, now current: (ItemID) -> ItemID) -> BoardID {
        var all: [OnBoard] = []
        for word in old.name.split(separator: " ") where word != "&" {
            if let person = UUID(uuidString: String(word)) { all.append(OnBoard(current(ItemID(person)))) } else if let last = all.indices.last {
                all[last].relative = [all[last].relative, String(word)].compactMap(\.self).joined(separator: " ")
            }
        }
        return switch all.count {
        case 1: id(all[0])
        case 2: id(of: Set(all))
        case 3: id(of: all[2], below: Set(all.prefix(2)))
        default: old
        }
    }
}

extension Sequence where Element: Hashable {
    func uniqued() -> [Element] {
        var seen: Set<Element> = []
        return filter { seen.insert($0).inserted }
    }
}
