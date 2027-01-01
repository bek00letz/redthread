import ProjectModel
import StoryMemory

/// Which scenes come before which in the story, as far as the text says. **The one place to ask for order.**
///
/// A date and an order are two things. A scene has `days` only where the text leads to a day with a year. But "3 May"
/// comes before "4 May" in any year, and "the next morning" comes after the scene before it on any day, so two scenes
/// can have an order without a day. Where nothing says it, there is none: the order of the book is never taken for it.
public struct TimeOrder: Hashable, Sendable {
    /// Which scene, as the project has it.
    public struct SceneKey: Hashable, Sendable {
        public var section: SectionID
        /// Nil for what stands before the first scene of a section.
        public var scene: SceneID?

        public init(_ section: SectionID, _ scene: SceneID?) { (self.section, self.scene) = (section, scene) }
    }

    /// Why a scene stands where it does in relation to an earlier one in the book.
    public struct Step: Hashable, Sendable {
        public enum Kind: Hashable, Sendable {
            case later, earlier
            /// On the same day, and the words don't say which comes first.
            case sameDay
        }

        public var from: SceneKey
        public var kind: Kind
        /// How many days lie between them, if the words say so, counted from where the other one ends. Negative for earlier.
        public var days: ClosedRange<Int>?
    }

    public struct Scene: Hashable, Sendable, Identifiable {
        public var id: SceneKey
        public var world: WorldID
        /// The words at its beginning that say when it is. Nil if there are none, or only in the title.
        public var words: Passage?
        /// The date its beginning or its title gives, as written. It may have no year.
        public var date: StoryDate?
        /// Only where a year is known. Everything else is an order.
        public var days: ClosedRange<DayNumber>?
        public var step: Step?
        /// How sure that is. Nil where nothing says when the scene is.
        public var judgement: Judgement?
    }

    public enum Relation: Hashable, Sendable { case before, sameDay, after }

    /// In the order of the book. Without those that wait for a place in it, and those not written yet.
    public let scenes: [Scene]

    private let positions: [SceneKey: Int]
    private let places: [Place]
    /// For each scene, those that come after it.
    private let later: [[UInt64]]

    public subscript(key: SceneKey) -> Scene? { positions[key].map { scenes[$0] } }

    /// Where the first stands in relation to the second. Nil when the text doesn't say.
    public func relation(of one: SceneKey, to other: SceneKey) -> Relation? {
        guard let first = positions[one], let second = positions[other], first != second else { return nil }
        if comes(first, before: second) { return .before }
        if comes(second, before: first) { return .after }
        guard let day = places[first].days, places[first].line == places[second].line, day.count == 1, day == places[second].days else { return nil }
        return .sameDay
    }

    private func comes(_ one: Int, before other: Int) -> Bool { later[one][other / 64] & 1 << (other % 64) != 0 }

    /// Days that can be compared with each other. The calendar is one line, and so are the entries of a diary that
    /// never names its year, or some scenes counted from each other.
    private struct Place: Hashable, Sendable {
        var line: Int?
        var days: ClosedRange<Int>?
        var clock: ClosedRange<Int>?

        func isBefore(_ other: Place) -> Bool {
            guard let line, line == other.line, let days, let then = other.days else { return false }
            if days.upperBound < then.lowerBound { return true }
            guard days.count == 1, days == then, let clock, let after = other.clock else { return false }
            return clock.upperBound < after.lowerBound
        }
    }
}

extension TimeOrder {
    /// A scene as it was read.
    struct Written: Hashable, Sendable {
        var key: SceneKey
        var world: WorldID
        var opening: Opening
        /// Whose papers each paragraph belongs to: a line that names a letter or a diary, or one the book has more than once.
        var hands: [BlockID: String]
        /// The same where it ends.
        var hand: String?
    }

    /// The line of the real calendar.
    private static let calendar = 0
    /// Dates without a year are counted in some year, a leap year.
    private static let someYear = 2000

    init(_ timeline: Timeline) {
        let written = timeline.input.scenes
        let times = Dictionary(grouping: timeline.moments.filter { $0.expression != nil }, by: { $0.expression!.passage.block })
        let sceneOf = Dictionary(written.enumerated().flatMap { index, one in one.opening.blocks.map { ($0, index) } }, uniquingKeysWith: { one, _ in one })
        var places: [Place] = [], scenes: [Scene] = [], edges = Array(repeating: [Int](), count: written.count)
        var lines = Self.calendar + 1
        var last: [WorldID: Int] = [:]
        /// Where the entries of a diary have come to: the last date above one, and the scene it stands in.
        struct Entry {
            var line: Int
            var days: ClosedRange<Int>
            var block: BlockID
            var scene: Int
        }
        var entries: [WorldID: Entry] = [:]

        /// A scene the text says nothing of can still be counted from: it is the first day of a line of its own.
        func begin(_ index: Int) -> ClosedRange<Int> {
            if let days = places[index].days { return days }
            (places[index].line, places[index].days) = (lines, 0...0)
            lines += 1
            return 0...0
        }
        /// Where a scene has come to when it ends. Nil when it moves in ways the words leave open.
        func end(_ index: Int) -> ClosedRange<Int>? {
            var days: ClosedRange<Int>? = begin(index)
            if written[index].opening.lasts { return nil }
            for moment in written[index].opening.blocks.flatMap({ times[$0] ?? [] }) {
                guard let own = moment.expression, own.passage != written[index].opening.words, own.telling == .narrated,
                      own.judgement.certainty >= .likely, let now = days else { continue }
                switch own.meaning {
                case .distance(let distance) where distance.isLater && !own.countsFromWords && !own.countsFromNext: days = distance.days(from: now)
                case .distance, .same, .age, .atAge, .event: continue
                case .date(let date):
                    guard date.years != nil || date.month != nil else { continue }
                    let then = date.years == nil ? date.days(after: now, isOtherHand: false) : places[index].line == Self.calendar ? moment.placement.days : nil
                    days = then.flatMap { $0.upperBound >= now.lowerBound ? $0 : nil }
                }
            }
            return days
        }

        for (index, one) in written.enumerated() {
            let opening = one.opening, before = last[one.world]
            places.append(Place())
            var scene = Scene(id: one.key, world: one.world)
            let moment = opening.expression.flatMap { timeline[.words($0)] }
            // The author may have said that the words are no date.
            var when = opening.expression != nil && moment == nil ? nil : opening.when
            if when != nil { scene.words = opening.words }
            if when == nil, opening.title == nil, opening.titleStep == nil, let words = opening.continues, let before, let hand = one.hands[words.block], hand == written[before].hand {
                (when, scene.words) = (.soon, words)
            }

            /// Places it some days from another scene.
            func step(from: Int, _ kind: Step.Kind, _ days: ClosedRange<Int>?, countedFrom start: ClosedRange<Int>?, on line: Int? = nil, _ judgement: Judgement) {
                scene.step = Step(from: written[from].key, kind: kind, days: days)
                scene.judgement = [judgement, scenes[from].step == nil && scenes[from].judgement == nil ? judgement : scenes[from].judgement ?? judgement].min { $0.certainty < $1.certainty }
                if let days, let start, let line = line ?? places[from].line {
                    places[index] = Place(line: line, days: start.lowerBound + days.lowerBound...start.upperBound + days.upperBound)
                }
                switch kind {
                case .later: edges[from].append(index)
                case .earlier: edges[index].append(from)
                case .sameDay: break
                }
            }
            func date(_ date: StoryDate) {
                scene.date = date
                let found = Judgement(.likely, [])
                if let days = date.days {
                    (scene.days, scene.judgement, places[index]) = (days, found, Place(line: Self.calendar, days: days))
                } else if let weekday = date.weekday, date.month == nil {
                    // From "Monday" to "Wednesday" it is two days, or some weeks more.
                    if let before, scenes[before].date?.weekday != nil, let was = scenes[before].date?.weekday, was != weekday, one.hands[opening.blocks[0]] == written[before].hand {
                        step(from: before, .later, nil, countedFrom: nil, found)
                    }
                } else if date.month != nil {
                    if let from = entries[one.world], let block = opening.words?.block ?? opening.blocks.first,
                       let days = date.days(after: from.days, isOtherHand: timeline.input.isOtherHand(block, from.block)) {
                        (places[index], scene.judgement) = (Place(line: from.line, days: days), found)
                        if places[index].line == Self.calendar { scene.days = days }
                    } else if let days = StoryDate(years: Self.someYear...Self.someYear, month: date.month, day: date.day).days {
                        (places[index], scene.judgement) = (Place(line: lines, days: days), found)
                        lines += 1
                    }
                }
            }
            func take(_ when: Opening.When, from before: Int?, isHead: Bool, _ judgement: Judgement) {
                if case .date(let words) = when { return date(words) }
                guard let before else { return }
                let entry = isHead ? entries[one.world].flatMap { $0.scene == before ? $0 : nil } : nil
                let start = entry?.days ?? (isHead ? begin(before) : end(before)), line = entry?.line
                switch when {
                case .date: break
                case .distance(let distance):
                    let days = distance.days(from: 0...0)
                    step(from: before, distance.isLater ? .later : .earlier, days, countedFrom: start, on: line, judgement)
                case .laterThatDay:
                    let was = places[before].clock, isNext = was.flatMap { was in opening.clock.map { $0.upperBound <= was.lowerBound } } ?? false
                    // An entry of a diary is on the day of the one before it. In a story the night may lie between.
                    step(from: before, .later, isNext ? 1...1 : written[before].opening.isHead || entry != nil ? 0...0 : 0...1, countedFrom: start, on: line, judgement)
                case .sameDay(let isAfter): step(from: before, isAfter ? .later : .sameDay, 0...0, countedFrom: start, on: line, judgement)
                case .soon: step(from: before, .later, nil, countedFrom: nil, judgement)
                }
            }

            if let moment, let link = timeline.link(of: moment), let from = sceneOf[link.passage.block], from < index {
                // The author said what it is counted from.
                let isOpening = written[from].opening.words.map { $0.isMeant(by: link.passage) } ?? false
                if link.isSame {
                    step(from: from, .sameDay, isOpening ? 0...0 : nil, countedFrom: places[from].days, .author)
                } else if case .distance(let distance) = when {
                    step(from: from, distance.isLater ? .later : .earlier, distance.days(from: 0...0), countedFrom: isOpening ? begin(from) : nil, .author)
                } else if let when {
                    take(when, from: from, isHead: true, .author)
                }
            } else if let when {
                take(when, from: before, isHead: opening.isHead, Judgement(.likely, []))
            }
            if when == nil, let title = opening.title {
                date(title)
            } else if when == nil, let step = opening.titleStep {
                take(step, from: before, isHead: false, Judgement(.likely, []))
            } else if case .date(let words)? = when, words.years == nil, let days = opening.title?.days.flatMap({ words.days(after: $0, isOtherHand: false) }) {
                // "1940" above "3 May"
                (scene.days, scene.judgement, places[index]) = (days, Judgement(.likely, []), Place(line: Self.calendar, days: days))
            }
            // What the timeline knows of the words counts more than what follows from the scene before.
            if let moment, let days = moment.placement.days, moment.judgement.certainty >= .likely, case .date = opening.when {
                (scene.days, scene.judgement) = (days, moment.judgement)
                (places[index].line, places[index].days) = (Self.calendar, days)
            }
            // "Later" at the head of an entry is on the day of the entry before.
            if scene.days == nil, opening.isHead, scene.step?.days == 0...0, places[index].line == Self.calendar { scene.days = places[index].days }
            places[index].clock = opening.clock
            // "Same day, morning" after "3 May, evening" says two things that don't fit, and the order counts.
            if let from = scene.step.flatMap({ step in written.firstIndex { $0.key == step.from } }), places[index].isBefore(places[from]) != (scene.step?.kind == .earlier) {
                places[index].clock = nil
            }
            scenes.append(scene)
            last[one.world] = index
            if scene.date?.month != nil || scene.days != nil, let line = places[index].line, let days = places[index].days {
                entries[one.world] = Entry(line: line, days: days, block: opening.words?.block ?? opening.blocks[0], scene: index)
            }
            // The entries further down in it.
            for moment in opening.blocks.flatMap({ times[$0] ?? [] }) {
                guard let own = moment.expression, own.isHead, own.passage != opening.words, let date = own.date else { continue }
                let was = entries[one.world], isOther = was.map { timeline.input.isOtherHand(own.passage.block, $0.block) } ?? false
                if let days = date.days {
                    entries[one.world] = Entry(line: Self.calendar, days: days, block: own.passage.block, scene: index)
                } else if let was, let days = date.days(after: was.days, isOtherHand: isOther) {
                    entries[one.world] = Entry(line: was.line, days: days, block: own.passage.block, scene: index)
                } else if let days = StoryDate(years: Self.someYear...Self.someYear, month: date.month, day: date.day).days {
                    entries[one.world] = Entry(line: lines, days: days, block: own.passage.block, scene: index)
                    lines += 1
                }
            }
        }
        self.scenes = scenes
        self.places = places
        positions = Dictionary(written.enumerated().map { ($1.key, $0) }, uniquingKeysWith: { one, _ in one })
        later = Self.reach(places, edges)
    }

    /// Everything that follows: if one comes before two, and two before three, one comes before three.
    private static func reach(_ places: [Place], _ edges: [[Int]]) -> [[UInt64]] {
        var edges = edges
        for (_, group) in Dictionary(grouping: places.indices.filter { places[$0].line != nil && places[$0].days != nil }, by: { places[$0].line! }) {
            for one in group { for other in group where places[one].isBefore(places[other]) { edges[one].append(other) } }
        }
        var result = Array(repeating: [UInt64](repeating: 0, count: places.count / 64 + 1), count: places.count)
        var state = Array(repeating: 0, count: places.count)
        for root in places.indices where state[root] == 0 {
            var stack = [root]
            while let at = stack.last {
                if state[at] == 0 {
                    state[at] = 1
                    stack += edges[at].filter { state[$0] == 0 }
                    continue
                }
                stack.removeLast()
                guard state[at] == 1 else { continue }
                // What is still being worked out would close a circle, and nothing comes before itself.
                for next in edges[at] where state[next] == 2 {
                    result[at][next / 64] |= 1 << (next % 64)
                    for word in result[at].indices { result[at][word] |= result[next][word] }
                }
                state[at] = 2
            }
        }
        return result
    }
}

extension Timeline {
    /// Which scenes come before which. Worked out when asked, so keep it as long as the timeline.
    public var order: TimeOrder { TimeOrder(self) }

    /// What the author said some words are counted from.
    fileprivate func link(of moment: Moment) -> (passage: Passage, isSame: Bool)? {
        guard let words = moment.expression?.passage else { return nil }
        return input.answers.lazy.reversed().compactMap { answer in
            guard !unplacedAnswers.contains(answer) else { return nil }
            switch answer {
            case .distance(let own, let from) where words.isMeant(by: own): return (from, false)
            case .sameTime(let one, let two) where words.isMeant(by: one): return (two, true)
            case .sameTime(let one, let two) where words.isMeant(by: two): return (one, true)
            default: return nil
            }
        }.first
    }
}

extension TimeReading {
    /// The scenes of the book, and whose papers each belongs to.
    var scenes: [TimeOrder.Written] {
        let sections = order.filter { !loose.contains($0) }.compactMap { known[$0] }
        let often = Dictionary(sections.flatMap(\.openings).compactMap(\.headline).map { ($0, 1) }, uniquingKeysWith: +)
        var hands: [WorldID: String] = [:]
        return sections.flatMap { section in
            section.openings.map { opening in
                if let line = opening.headline, opening.isPaper || often[line]! > 1 { hands[section.world] = line }
                var own: [BlockID: String] = [:]
                for block in opening.blocks {
                    if let line = section.papers[block] { hands[section.world] = line }
                    own[block] = hands[section.world]
                }
                return TimeOrder.Written(key: .init(section.section.id, opening.scene), world: section.world, opening: opening, hands: own, hand: hands[section.world])
            }
        }
    }
}
