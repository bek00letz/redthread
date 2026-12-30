import Foundation

/// Checks every answer against what the author said, and keeps only what holds.
struct Sorter {
    let told: Told
    private(set) var scenes: [IdeaReading.Scene] = []
    private(set) var times: [IdeaAnswer.Time] = []
    private(set) var gaps: [IdeaReading.Gap] = []
    private(set) var dropped: [String] = []
    private var things: [KnownCard.Kind: [IdeaReading.Card]] = [:]

    init(told: Told) { self.told = told }

    func cards(_ kind: KnownCard.Kind) -> [IdeaReading.Card] { things[kind] ?? [] }

    func words(of pieces: Set<Int>) -> String { told.passages(pieces).joined(separator: " … ") }

    mutating func add(_ answer: IdeaAnswer, from part: Range<Int>) {
        for (kind, found) in [(KnownCard.Kind.person, answer.people), (.place, answer.places)] {
            var here: Set<String> = []
            for thing in found { add(thing, kind, from: part, &here) }
        }
        for (index, scene) in answer.scenes.enumerated() {
            // A piece belongs to one scene, the first that asks for it.
            let taken = scenes.reduce(into: Set<Int>()) { $0.formUnion($1.pieces) }
            let own = valid(scene.pieces, part).subtracting(taken)
            guard let first = own.min() else {
                dropped.append("scene: \(scene.title)")
                continue
            }
            let title = told.places(of: scene.title, in: own).first
            if title == nil, !scene.title.isEmpty { dropped.append("title: \(scene.title)") }
            scenes.append(.init(
                title: title ?? told.opening(of: first), hasOpeningWordsAsTitle: title == nil, pieces: own, order: .asTold
            ))
            times.append(index < answer.times.count ? answer.times[index] : .init(.notSaid))
        }
    }

    private mutating func add(_ thing: IdeaAnswer.Thing, _ kind: KnownCard.Kind, from part: Range<Int>, _ here: inout Set<String>) {
        let own = valid(thing.pieces, part)
        // The model may write "the baker" where the author said "this baker", so the first word may differ.
        let shorter = Told.words(in: thing.words).dropFirst().map(\.plain).joined(separator: " ")
        var spots = told.places(of: thing.words, in: Set(part))
        if spots.isEmpty, shorter.count > 3 { spots = told.places(of: shorter, in: Set(part)) }
        guard let title = spots.first(where: { own.contains(told.piece(at: $0)) }) ?? spots.first else {
            dropped.append("\(kind.rawValue): \(thing.words)")
            return
        }
        let named = Set(spots.map(told.piece(at:)))
        let name = Told.plain(told.said(title))
        if let old = things[kind]?.firstIndex(where: { Told.plain(told.said($0.title)) == name }) {
            things[kind]![old].named.formUnion(named)
            things[kind]![old].thought.formUnion(own.subtracting(named))
            if !here.insert(name).inserted { gaps.append(.init(piece: told.piece(at: title), kind: .oneOrTwo)) }
        } else {
            here.insert(name)
            things[kind, default: []].append(.init(title: title, named: named, thought: own.subtracting(named)))
        }
    }

    mutating func add(gaps found: [IdeaAnswer.Gap], from part: Range<Int>) {
        var seen: Set<Int> = []
        for gap in found.prefix(3) {
            guard let piece = valid([gap.piece], part).first, seen.insert(piece).inserted else { continue }
            gaps.append(.init(piece: piece, kind: .missing(gap.missing)))
        }
    }

    /// Scenes stay where they were told. One moves only if the author's own words say so.
    func ordered(_ times: [IdeaAnswer.Time]) -> [IdeaReading.Scene] {
        var line: [Int] = [], order: [Int: IdeaReading.Order] = [:]
        let byTelling = scenes.indices.sorted { scenes[$0].pieces.min()! < scenes[$1].pieces.min()! }
        for (position, index) in byTelling.enumerated() {
            let time = index < times.count ? times[index] : .init(.notSaid)
            let first = scenes[index].pieces.min()!
            let near = scenes[index].pieces.union(first > 0 ? [first - 1] : [])
            let clue = told.places(of: time.clue, in: near).first
            order[index] = clue.map { .said($0) } ?? .asTold
            let previous = position > 0 ? line.firstIndex(of: byTelling[position - 1])! : -1
            switch (time.when, clue) {
            case (.first, .some): line.insert(index, at: 0)
            case (.before, .some) where position > 0: line.insert(index, at: previous)
            case (.after, _), (.last, .some): line.insert(index, at: time.when == .last ? line.count : previous + 1)
            default:
                line.insert(index, at: previous + 1)
                order[index] = position == 0 ? .asTold : .unsure
            }
        }
        return line.map { index in
            var scene = scenes[index]
            scene.order = order[index]!
            return scene
        }
    }

    /// Numbers that belong to this part, counted from 0.
    private func valid(_ numbers: [Int], _ part: Range<Int>) -> Set<Int> {
        Set(numbers.map { $0 - 1 + part.lowerBound }.filter(part.contains))
    }

    /// Whether two titles share a word that starts with a capital in both. "Old Tom" and "Tom Reed" do.
    static func shareAName(_ one: String, _ two: String) -> Bool {
        if Told.plain(one) == Told.plain(two) { return true }
        func names(_ text: String) -> Set<String> {
            Set(Told.words(in: text).filter { text[$0.range].first!.isUppercase }.map(\.plain))
        }
        return !names(one).isDisjoint(with: names(two))
    }
}
