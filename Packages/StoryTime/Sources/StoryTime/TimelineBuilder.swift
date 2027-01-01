import ProjectModel
import StoryMemory

/// Works out a timeline in four steps: the author's answers, what each distance is counted from, places without
/// births, then births and what rests on them.
///
/// Nothing can depend on itself. The author's links are refused when they close a circle, the others only lead back
/// in the text or to a date, and a birth is only worked out from places that need no birth.
struct TimelineBuilder {
    struct Result {
        var moments: [Moment] = []
        var anchors: [WorldID: MomentID] = [:]
        var mismatches: [Mismatch] = []
        var openDistances: [OpenDistance] = []
        var unplacedAnswers: [TimeAnswer] = []
    }

    struct Birth {
        var days: ClosedRange<DayNumber>
        var from: [Int]
        var judgement: Judgement
        var movement: Moment.Movement
        var world: WorldID
    }

    private struct Placed {
        var placement = Placement.unknown
        var judgement = Judgement(.question, [])
        var dependsOn: [MomentID] = []
        var movement = Moment.Movement.withTheStory
    }

    private let input: Timeline.Input
    private var all: [TimeExpression]
    private let byBlock: [BlockID: [Int]]
    private var result = Result()

    // What the author said, by the expressions it is about.
    private var anchors: [WorldID: Int] = [:]
    private var links: [Int: (to: Int, answer: TimeAnswer)] = [:]
    private var isSame: Set<Int> = []
    private var real: Set<Int> = []
    private var removed: Set<Int> = []
    private var confirmed: Set<Int> = []
    private var sameDates: [(Int, Int)] = []
    private var births: [Who: Birth] = [:]
    private var allowed: [Set<Int>] = []

    private var base: [Int?]
    /// Counted from another paragraph. Good enough to place something, not to ask about it.
    private var isFar: Set<Int> = []
    /// Heads of entries that stand among other papers than the one before them.
    private var isOtherHand: Set<Int> = []
    private var placed: [Placed]
    private var changes: Changes
    private var shifts: [WorldID: Shift] = [:]
    /// Where everything was before the move. "7 April" keeps its year from there, and moves like any other date.
    private var unmoved: [ClosedRange<DayNumber>?] = []

    init(_ input: Timeline.Input) {
        self.input = input
        changes = input.changes
        let all = input.expressions
        self.all = all
        byBlock = Dictionary(grouping: all.indices, by: { all[$0].passage.block })
        base = Array(repeating: nil, count: all.count)
        placed = Array(repeating: Placed(), count: all.count)
    }

    private func id(_ index: Int) -> MomentID { .words(all[index].id) }

    mutating func build() -> Result {
        takeAnswers()
        linkFound()
        chooseAnchors()
        let authorBirths = births
        if !shifts.isEmpty {
            let changed = (changes, shifts)
            (changes, shifts) = (Changes(), [:])
            place(births: [:])
            unmoved = placed.map(\.placement.days)
            (changes, shifts) = changed
        }
        place(births: [:])
        births = findBirths(authorBirths)
        place(births: births)
        findMismatches()
        result.moments = all.indices.filter { !removed.contains($0) }.map { index in
            Moment(
                id: id(index), world: all[index].world, expression: all[index], placement: placed[index].placement,
                judgement: placed[index].judgement, dependsOn: placed[index].dependsOn, movement: placed[index].movement
            )
        }
        result.moments += births.map { who, birth in
            Moment(
                id: .birth(who), world: birth.world, expression: nil, placement: Placement(birth.days),
                judgement: birth.judgement, dependsOn: birth.from.map(id), movement: birth.movement
            )
        }.sorted { ($0.placement.days!.lowerBound, "\($0.id)") < ($1.placement.days!.lowerBound, "\($1.id)") }
        return result
    }

    // MARK: Answers

    private func find(_ passage: Passage) -> Int? {
        byBlock[passage.block]?.first { all[$0].passage.isMeant(by: passage) }
    }

    private mutating func takeAnswers() {
        for answer in input.answers {
            var isPlaced = false
            switch answer {
            case .anchor(let passage):
                if let index = find(passage), all[index].date?.year != nil {
                    anchors[all[index].world] = index
                    confirm(index)
                    isPlaced = true
                }
            case .realHistory(let passage):
                if let index = find(passage), all[index].date?.years != nil {
                    confirm(index)
                    real.insert(index)
                    isPlaced = true
                }
            case .notADate(let passage):
                if let index = find(passage) {
                    removed.insert(index)
                    if anchors[all[index].world] == index { anchors[all[index].world] = nil }
                    isPlaced = true
                }
            case .notTheirs(let passage, let item):
                if let index = find(passage) {
                    if item == nil || all[index].who == .item(item!) { all[index].who = nil }
                    isPlaced = true
                }
            case .distance(let passage, let from):
                if let index = find(passage), let start = find(from) {
                    switch all[index].meaning {
                    case .distance, .same: isPlaced = link(index, to: start, answer)
                    case .date(let date) where date.years == nil && date.month != nil: isPlaced = link(index, to: start, answer)
                    case .date, .age, .atAge, .event: break
                    }
                    if isPlaced { isSame.remove(index) }
                }
            case .sameTime(let one, let two):
                if let first = find(one), let second = find(two), first != second, all[first].world == all[second].world {
                    let hasDate = (all[first].date?.years != nil, all[second].date?.years != nil)
                    if hasDate.0, hasDate.1 {
                        sameDates.append((first, second))
                        isPlaced = true
                    } else {
                        let (child, parent) = hasDate.0 ? (second, first) : (first, second)
                        isPlaced = link(child, to: parent, answer)
                        if isPlaced { isSame.insert(child) }
                    }
                    if isPlaced { confirm(first); confirm(second) }
                }
            case .born(let item, let date, let isReal, let world):
                if let days = date.days {
                    births[.item(item)] = Birth(
                        days: days, from: [], judgement: .author, movement: isReal || input.isFactual ? .fixed : .withTheStory, world: world
                    )
                    isPlaced = true
                }
            case .fits(let passages):
                let found = passages.compactMap(find)
                isPlaced = found.count == passages.count
                if isPlaced { allowed.append(Set(found)) }
            }
            if !isPlaced { result.unplacedAnswers.append(answer) }
        }
        // Words that are no date can't be counted from either.
        for (index, link) in links where removed.contains(index) || removed.contains(link.to) {
            links[index] = nil
            isSame.remove(index)
            if !removed.contains(index) { result.unplacedAnswers.append(link.answer) }
        }
    }

    private mutating func confirm(_ index: Int) {
        confirmed.insert(index)
        removed.remove(index)
        real.remove(index)
    }

    private mutating func link(_ index: Int, to start: Int, _ answer: TimeAnswer) -> Bool {
        guard all[index].world == all[start].world else { return false }
        var next: Int? = start
        while let at = next {
            if at == index { return false }
            next = links[at]?.to
        }
        links[index] = (start, answer)
        confirm(index)
        return true
    }

    // MARK: What a distance is counted from

    private mutating func linkFound() {
        var lastOfWorld: [WorldID: Int] = [:], lastHead: [WorldID: Int] = [:]
        var start = 0
        while start < all.count, all[start].meaning != .event {
            let end = all[start...].firstIndex { $0.section != all[start].section || $0.meaning == .event } ?? all.count
            linkSection(start..<end, &lastOfWorld, &lastHead)
            start = end
        }
        for (index, link) in links { base[index] = link.to }
        guard !links.isEmpty else { return }
        // An answer may have turned a found link into a circle. The answer stays and the found link goes.
        for index in all.indices where links[index] == nil && base[index] != nil {
            var next = base[index], steps = 0
            while let at = next, at != index, steps <= all.count { (next, steps) = (base[at], steps + 1) }
            if next != nil { base[index] = nil }
        }
    }

    private mutating func linkSection(_ range: Range<Int>, _ lastOfWorld: inout [WorldID: Int], _ lastHead: inout [WorldID: Int]) {
        /// What the story has reached, and whether it has only gone forward so far in this section.
        var main: Int?, before: Int?, latest: ClosedRange<DayNumber>?, isSteady = true
        var letterHead: Int?, nearby: [Int] = []
        /// Where this paragraph was before it stepped back, as in "It was 2035. In the book it was 1740."
        var outer: (index: Int, days: ClosedRange<DayNumber>)?
        for index in range where !removed.contains(index) {
            let own = all[index]
            if index > range.lowerBound, all[index - 1].passage.block != own.passage.block { (nearby, outer) = ([], nil) }
            let counts: Bool
            switch own.meaning {
            // A whole century is no place to count three days from.
            case .date(let date): counts = date.year != nil || date.years == nil && date.month != nil
            case .distance, .atAge: counts = true
            // "That year" only points back, and says less than what it points to.
            case .same, .age, .event: counts = false
            }

            if own.countsFromNext, index + 1 < range.upperBound, !removed.contains(index + 1) {
                base[index] = index + 1
            } else if own.countsFromNext || own.countsFromWords {
                open(index, [])
            } else if own.ages != nil, let dates = dates(besides: index, in: range) {
                // "Seventeen in 1911 and thirty in 1915": with two dates nobody can tell which.
                if dates.count == 1 { base[index] = dates[0] }
            } else if case .atAge = own.meaning {
                // Without a date in the sentence it is counted from the birth.
            } else if own.isHead, own.date?.month != nil, own.date?.years == nil, let head = lastHead[own.world] {
                // One entry goes on from the one before, across chapters too.
                base[index] = head
                isFar.insert(index)
                if let hand = input.hands[own.passage.block], let other = input.hands[all[head].passage.block], hand != other { isOtherHand.insert(index) }
            } else if needsBase(own) {
                let near = own.countsFromNow ? nil : nearby.last { all[$0].telling.isTold || all[$0].telling == own.telling }
                let far = own.telling == .letter ? letterHead : main
                if let near, let outer, !continues(near, index) {
                    // It may go on from the date it stepped back to, or from the time before that.
                    open(index, [near, outer.index])
                } else if let near {
                    base[index] = near
                } else if let far, isSteady || own.telling == .letter {
                    base[index] = far
                    isFar.insert(index)
                } else {
                    open(index, [main, before, lastOfWorld[own.world]].compactMap { $0 })
                }
            }

            if own.isHead, own.date?.month != nil || own.date?.year != nil { lastHead[own.world] = index }
            guard counts else { continue }
            nearby.append(index)
            if own.telling.isTold, let days = own.date?.days {
                if let known = outer { if days.upperBound >= known.days.lowerBound { outer = nil } }
                else if let main, let latest, days.upperBound < latest.lowerBound { outer = (main, latest) }
            }
            if own.telling == .letter, own.date != nil { letterHead = index }
            guard own.telling == .narrated, own.event != .born, own.judgement.certainty >= .likely else { continue }
            if case .atAge = own.meaning { continue }
            if case .distance(let distance) = own.meaning, !distance.isLater { continue }
            if let days = own.date?.days {
                if let latest, days.upperBound < latest.lowerBound { isSteady = false }
                latest = days
            }
            (before, main) = (main, index)
        }
        if let main { lastOfWorld[all[main].world] = main }
    }

    /// Whether a sentence goes straight on from another: the same one or the next, told in the same way.
    private func continues(_ one: Int, _ next: Int) -> Bool {
        all[next].sentence - all[one].sentence <= 1 && all[one].telling == all[next].telling && all[one].event != .born
    }

    private func needsBase(_ own: TimeExpression) -> Bool {
        switch own.meaning {
        case .date(let date): date.years == nil && date.month != nil && own.telling.isTold
        case .distance, .same, .age, .atAge: true
        case .event: false
        }
    }

    /// The dates in the same sentence, for an age: "She was nine in 1911." Nil when there are none.
    private func dates(besides index: Int, in range: Range<Int>) -> [Int]? {
        func isBeside(_ other: Int) -> Bool {
            range.contains(other) && all[other].passage.block == all[index].passage.block && all[other].sentence == all[index].sentence
        }
        var first = index, last = index
        while isBeside(first - 1) { first -= 1 }
        while isBeside(last + 1) { last += 1 }
        let dates = (first...last).filter {
            all[$0].date?.year != nil && all[$0].event != .born && all[$0].telling == all[index].telling && !removed.contains($0)
        }
        return dates.isEmpty ? nil : dates
    }

    private mutating func open(_ index: Int, _ candidates: [Int]) {
        guard links[index] == nil, all[index].telling.isTold, all[index].ages == nil else { return }
        result.openDistances.append(OpenDistance(passage: all[index].passage, candidates: candidates.map(id)))
    }

    // MARK: Anchors

    private func movement(ofDate index: Int) -> Moment.Movement {
        if real.contains(index) || input.isFactual { return .fixed }
        if confirmed.contains(index) { return .withTheStory }
        return all[index].mayBeHistory || !all[index].telling.isTold ? .undecided : .withTheStory
    }

    private mutating func chooseAnchors() {
        for index in all.indices where anchors[all[index].world] == nil && !removed.contains(index) {
            let own = all[index]
            guard own.date?.days != nil, own.date?.year != nil, own.telling == .narrated, own.event != .born, !real.contains(index),
                  own.judgement.certainty >= .likely, movement(ofDate: index) != .undecided else { continue }
            anchors[own.world] = index
        }
        result.anchors = anchors.mapValues(id)
        for (world, target) in changes.anchors {
            guard let anchor = anchors[world], let words = all[anchor].date, !input.isFactual else { continue }
            shifts[world] = Shift(from: words, to: target)
        }
    }

    // MARK: Places

    private mutating func place(births: [Who: Birth]) {
        var isDone = Array(repeating: false, count: all.count)
        for index in all.indices where !isDone[index] && !removed.contains(index) {
            // Follows the chain down to where it begins, then works back up.
            var chain = [index]
            while let next = base[chain[chain.count - 1]], !isDone[next] { chain.append(next) }
            for one in chain.reversed() {
                placed[one] = placement(of: one, births)
                isDone[one] = true
            }
        }
    }

    private func placement(of index: Int, _ births: [Who: Birth]) -> Placed {
        let own = all[index]
        let reading = confirmed.contains(index) ? Judgement.author : own.judgement
        if let date = own.date, date.years != nil {
            let movement = movement(ofDate: index)
            var days = date.days
            if let changed = changes.dates[own.id] ?? (anchors[own.world] == index ? changes.anchors[own.world] : nil) {
                days = changed.days
            } else if movement == .withTheStory, let shift = shifts[own.world] {
                days = days.map { shift($0) }
            }
            guard let days else { return Placed(movement: movement) }
            return Placed(placement: Placement(days), judgement: reading, movement: movement)
        }
        if let from = base[index] {
            let start = placed[from]
            let link = links[index] == nil ? Judgement(.likely, []) : .author
            if own.date != nil, start.movement == .withTheStory, let shift = shifts[own.world], let days = unmoved[index] {
                return Placed(placement: Placement(shift(days)), judgement: reading, dependsOn: [id(from)], movement: start.movement)
            }
            if own.isHead, let date = own.date, links[index] == nil, !isSame.contains(index) {
                let days = start.placement.days.flatMap { date.days(after: $0, isOtherHand: isOtherHand.contains(index)) }
                return Placed(
                    placement: days.map { Placement($0) } ?? .unknown, judgement: days == nil ? Judgement(.question, []) : [reading, link, start.judgement].min { $0.certainty < $1.certainty }!,
                    dependsOn: [id(from)], movement: days == nil ? .withTheStory : start.movement
                )
            }
            let found = placement(of: own, from: start.placement.days, id(from), isSame: isSame.contains(index))
            if found != .unknown {
                return Placed(
                    placement: found, judgement: [reading, link, start.judgement].min { $0.certainty < $1.certainty }!,
                    dependsOn: [id(from)], movement: start.movement
                )
            }
        }
        if let who = own.who, let birth = births[who], let ages = changes.ages[own.id].map({ $0...$0 }) ?? own.ages {
            let low = Days.adding(years: ages.lowerBound, months: 0, to: birth.days.lowerBound)
            let high = Days.adding(years: ages.upperBound + 1, months: 0, to: birth.days.upperBound) - 1
            return Placed(
                placement: Placement(low...max(low, high)), judgement: [own.judgement, birth.judgement].min { $0.certainty < $1.certainty }!,
                dependsOn: [.birth(who)], movement: birth.movement
            )
        }
        return Placed(dependsOn: base[index].map { [id($0)] } ?? [])
    }

    private func placement(of own: TimeExpression, from start: ClosedRange<DayNumber>?, _ from: MomentID, isSame: Bool) -> Placement {
        if isSame { return start.map { Placement($0) } ?? .unknown }
        switch own.meaning {
        case .distance(let distance):
            if let days = start.flatMap(distance.days) { return Placement(days) }
            return distance.isLater ? .after(from) : .before(from)
        case .age, .atAge: return start.map { Placement($0) } ?? .unknown
        case .same(let unit, let date):
            guard let start else { return .unknown }
            let low = Days.civil(start.lowerBound), high = Days.civil(start.upperBound)
            if date.season != nil { return Placement(StoryDate(years: low.year...high.year, season: date.season).days!) }
            switch unit {
            case .day, nil: return Placement(start)
            case .week: return Placement(start.lowerBound - 6...start.upperBound + 6)
            case .month: return Placement(Days.number(low.year, low.month, 1)...Days.number(high.year, high.month, Days.length(high.year, high.month)))
            case .year: return Placement(Days.year(low.year...high.year))
            }
        case .date(let date):
            // "2 June" after a date in the same year. Earlier in the year it may be the next one, or a memory.
            guard let start, date.month != nil else { return .unknown }
            let year = Days.civil(start.lowerBound).year
            guard Days.civil(start.upperBound).year == year, let days = StoryDate(year, date.month, date.day).days,
                  days.upperBound >= start.lowerBound else { return .unknown }
            return Placement(days)
        case .event: return .unknown
        }
    }

    // MARK: Births

    /// The days a birth can have been, if someone was this old then.
    static func birth(_ ages: ClosedRange<Int>, on days: ClosedRange<DayNumber>) -> ClosedRange<DayNumber> {
        let low = Days.adding(years: -ages.upperBound - 1, months: 0, to: days.lowerBound) + 1
        return low...max(low, Days.adding(years: -ages.lowerBound, months: 0, to: days.upperBound))
    }

    /// What the text says about each birth, in reading order. Only what is told counts, not what somebody says.
    private func evidence() -> [(who: Who, index: Int, days: ClosedRange<DayNumber>, isBirth: Bool)] {
        all.indices.compactMap { index in
            let own = all[index]
            guard let who = own.who, !removed.contains(index), own.telling.isTold, own.judgement.certainty >= .likely,
                  let days = placed[index].placement.days else { return nil }
            if own.event == .born, own.date?.years != nil { return (who, index, days, true) }
            guard base[index] != nil, let ages = changes.ages[own.id].map({ $0...$0 }) ?? own.ages else { return nil }
            return (who, index, Self.birth(ages, on: days), false)
        }
    }

    private func findBirths(_ said: [Who: Birth]) -> [Who: Birth] {
        var result = said.mapValues { birth in
            var birth = birth
            if birth.movement == .withTheStory, let shift = shifts[birth.world] { birth.days = shift(birth.days) }
            return birth
        }
        for (who, found) in Dictionary(grouping: evidence(), by: \.who) {
            func birth(_ used: [(who: Who, index: Int, days: ClosedRange<DayNumber>, isBirth: Bool)], _ days: ClosedRange<DayNumber>) -> Birth {
                Birth(days: days, from: used.map(\.index), judgement: Judgement(.likely, []), movement: placed[used[0].index].movement, world: all[used[0].index].world)
            }
            // An age the author is trying out decides, then the author's answer, then a date with the ages.
            if let tried = found.first(where: { changes.ages[all[$0.index].id] != nil }) {
                result[who] = birth([tried], tried.days)
            } else if result[who] == nil {
                // Every age that agrees narrows it down.
                let start = found.first(where: \.isBirth) ?? found[0]
                var used = [start], days = start.days
                for next in found where next.index != start.index && next.days.overlaps(days) {
                    days = days.clamped(to: next.days)
                    used.append(next)
                }
                result[who] = birth(used, days)
            }
        }
        return result
    }

    // MARK: What doesn't fit

    /// Whether a place rests on a date with a year, and only on words that leave little open.
    private func isClear(_ index: Int) -> Bool {
        var next: Int? = index
        while let at = next {
            if all[at].date?.year != nil { return all[at].judgement.certainty >= .likely }
            guard links[at] != nil || !isFar.contains(at) else { return false }
            if case .distance(let distance) = all[at].meaning, links[at] == nil, distance.unit == .month || distance.unit == .year { return false }
            next = base[at]
        }
        return false
    }

    /// The date with a year that a place rests on.
    private func root(_ index: Int) -> Int {
        var at = index
        while all[at].date?.years == nil, let next = base[at] { at = next }
        return at
    }

    private mutating func ask(_ reason: Mismatch.Reason, _ indices: [Int], about who: Who? = nil) {
        guard !allowed.contains(Set(indices)) else { return }
        result.mismatches.append(Mismatch(reason: reason, passages: indices.map { all[$0].passage }, who: who))
    }

    private mutating func findMismatches() {
        // Whoever looks at what would follow from a change asks for something else. See `Consequences`.
        guard input.changes == Changes() else { return }
        for index in all.indices where !removed.contains(index) && all[index].telling.isTold && all[index].judgement.certainty >= .likely {
            guard var date = all[index].date else { continue }
            if !date.exists { ask(.noSuchDay, [index]); continue }
            if date.years != nil {
                if date.weekdayIsWrong { ask(.weekday, [index]) }
            } else if date.weekday != nil, date.day != nil, isClear(index), case .exact(let day) = placed[index].placement {
                date.years = Days.civil(day).year...Days.civil(day).year
                if date.weekdayIsWrong { ask(.weekday, [index, root(index)]) }
            }
        }
        for (one, two) in sameDates where !all[one].date!.overlaps(all[two].date!) { ask(.notTheSameTime, [one, two]) }
        findAgeMismatches()
        findJourneys()
    }

    /// Apart by more than this many years, it is more likely another person with the same name.
    private static let sameNameYears = 40

    private mutating func findAgeMismatches() {
        let clear = evidence().filter { isClear($0.index) }
        var first: [Who: (index: Int?, days: ClosedRange<DayNumber>)] = [:]
        for (who, birth) in births where birth.from.isEmpty { first[who] = (nil, birth.days) }
        for one in clear where one.isBirth && first[one.who] == nil { first[one.who] = (one.index, one.days) }
        for one in clear {
            guard let known = first[one.who] else {
                first[one.who] = (one.index, one.days)
                continue
            }
            let gap = max(known.days.lowerBound - one.days.upperBound, one.days.lowerBound - known.days.upperBound)
            // Old calendars differ by days, and before 1753 also in when the year began.
            let year = Days.civil(one.days.lowerBound).year
            let slack = year < 1753 ? 366 : year < StoryDate.newCalendarEverywhere ? 13 : 0
            if gap > slack, gap < Self.sameNameYears * 365 { ask(.age, [known.index, one.index].compactMap { $0 }, about: one.who) }
        }
    }

    private mutating func findJourneys() {
        var leaving: [Who: Int] = [:]
        for index in all.indices where !removed.contains(index) {
            let own = all[index]
            guard let who = own.who, own.event == .left || own.event == .arrived, own.telling == .narrated, isClear(index),
                  let days = placed[index].placement.days else { continue }
            if own.event == .left {
                leaving[who] = index
            } else if let left = leaving.removeValue(forKey: who), all[left].section == own.section,
                      // More than a year before, it was another journey.
                      case let gap = placed[left].placement.days!.lowerBound - days.upperBound, (1...366).contains(gap) {
                ask(.journey, [left, index], about: who)
            }
        }
    }
}

extension TimeExpression {
    var ages: ClosedRange<Int>? {
        switch meaning {
        case .age(let ages), .atAge(let ages): ages
        case .date, .distance, .same, .event: nil
        }
    }
}

extension StoryDate {
    /// Whether both can mean the same day.
    func overlaps(_ other: StoryDate) -> Bool {
        guard let one = days, let two = other.days else { return true }
        return one.overlaps(two)
    }
}
