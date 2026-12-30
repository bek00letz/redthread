import ProjectModel
import StoryMemory

/// Something the author thinks of changing.
public enum TimeChange: Hashable, Sendable {
    /// Moves the whole story. "1924" for "3 April 1911" keeps the day and the month.
    case anchor(in: WorldID, to: StoryDate)
    /// Moves one date and what is counted from it. For the anchor's own words it is the same as moving the anchor.
    case date(TimeExpression.ID, to: StoryDate)
    /// "Make her eleven."
    case age(TimeExpression.ID, to: Int)
}

/// What the author is thinking of, beside what the text says. Nothing here touches the text.
struct Changes: Hashable, Sendable {
    var anchors: [WorldID: StoryDate] = [:]
    var dates: [TimeExpression.ID: StoryDate] = [:]
    var ages: [TimeExpression.ID: Int] = [:]
}

/// What follows from a change. It says where the author is needed and why, and offers no wording.
public struct Consequences: Hashable, Sendable {
    public enum Reason: Hashable, Sendable {
        /// Counted from something that moved, so the words still hold.
        case distance
        /// The words name a date that has moved.
        case date
        /// The day falls on another weekday now.
        case weekday
        /// 29 February, in a year that has none.
        case noSuchDay
        /// Somebody is another age then.
        case age
        /// Somebody was born at another time.
        case birth
        case realHistory
        /// A war, a coronation or the like is named beside it.
        case mayBeHistory
        /// Somebody says it, or it is in a dream, a tale or a plan.
        case said
        /// A date without a year, or a decade, that the words don't place, so nobody can tell whether it still holds.
        case noYear
        /// A number or a word that could be a date, but the words around it were not understood.
        case mayBeADate
    }

    public struct Item: Hashable, Sendable {
        public var id: MomentID
        /// Nil for a birth nobody wrote down.
        public var passage: Passage?
        /// Both unknown when the words were not placed.
        public var before: Placement
        public var after: Placement
        public var reasons: [Reason]
    }

    /// All in reading order.
    public var movesAlong: [Item] = []
    public var needsAuthor: [Item] = []
    public var stays: [Item] = []
    public var undecided: [Item] = []
    /// The timeline as it would be.
    public var timeline: Timeline
    /// The author's answers as they would be, with the births that move along.
    public var answers: [TimeAnswer]
}

extension Timeline {
    /// The timeline as it would be. Nil if the words are not there, or the new date is no date with a year.
    ///
    /// It is worked out from the text and all changes together, so changing something back gives what was there before.
    public func after(_ change: TimeChange) -> Timeline? {
        var next = input
        func date(_ id: TimeExpression.ID, _ new: StoryDate) -> StoryDate?? {
            guard let words = self[.words(id)]?.expression?.date, words.year != nil, new.year != nil, new.exists else { return nil }
            let full = new.completed(from: words)
            return .some((full.years, full.month, full.day) == (words.years, words.month, words.day) ? nil : full)
        }
        switch change {
        case .anchor(let world, let new):
            guard case .words(let id)? = anchors[world], let changed = date(id, new) else { return nil }
            next.changes.anchors[world] = changed
        case .date(let id, let new):
            if let world = self[.words(id)]?.world, anchors[world] == .words(id) { return after(.anchor(in: world, to: new)) }
            guard let changed = date(id, new) else { return nil }
            next.changes.dates[id] = changed
        case .age(let id, let new):
            guard let ages = self[.words(id)]?.expression?.ages, (0...150).contains(new) else { return nil }
            next.changes.ages[id] = ages == new...new ? nil : new
        }
        return Timeline(next)
    }

    /// What follows from a change, compared with the timeline as it is now.
    public func consequences(of change: TimeChange) -> Consequences? {
        guard let new = after(change) else { return nil }
        var result = Consequences(timeline: new, answers: input.answers)
        var moved: WorldID?, shift: Shift?
        if case .anchor(let world, _) = change { moved = world }
        if case .date(let id, _) = change, let world = self[.words(id)]?.world, anchors[world] == .words(id) { moved = world }
        if let moved, let from = date(ofAnchor: moved), let to = new.date(ofAnchor: moved) { shift = Shift(from: from, to: to) }
        /// Words without a place on the timeline are named only if the move could make them wrong.
        func mayBreak(_ words: TimeExpression) -> Bool { shift.map { words.date?.mayBreak(with: $0) ?? false } ?? false }

        let hasChanged = new.input.changes != input.changes
        // In reading order, with the births after them. Words that were not understood have no moment.
        let births = moments.filter { $0.expression == nil }.map { ($0.id, TimeExpression?.none) }
        for (id, words) in input.words.map({ (MomentID.words($0.id), $0) }) + births {
            guard let old = self[id], let now = new[id] else {
                if let words, words.isUnread, words.world == moved, hasChanged, words.otherUse == nil, isNear(words), mayBreak(words) {
                    let item = Consequences.Item(id: id, passage: words.passage, before: .unknown, after: .unknown, reasons: [.mayBeADate])
                    if input.isFactual { result.stays.append(item) } else { result.undecided.append(item) }
                }
                continue
            }
            let hasMoved = old.placement != now.placement
            func item(_ reasons: [Consequences.Reason]) -> Consequences.Item {
                .init(id: old.id, passage: old.expression?.passage, before: old.placement, after: now.placement, reasons: reasons)
            }
            guard let own = old.expression else {
                if hasMoved { result.movesAlong.append(item([.distance])) }
                continue
            }
            let isInMovedWorld = hasChanged && old.world == moved && anchors[old.world] != old.id
            if isInMovedWorld, !hasMoved, own.date?.years != nil, old.movement != .withTheStory {
                if old.movement == .fixed {
                    result.stays.append(item([.realHistory]))
                } else {
                    result.undecided.append(item([own.telling.isTold ? .mayBeHistory : .said]))
                }
            } else if isInMovedWorld, own.date?.exists == false {
                result.needsAuthor.append(item([.noSuchDay]))
            } else if isInMovedWorld, own.date?.years == nil, old.placement == .unknown, mayBreak(own) {
                let reason = own.judgement.certainty < .likely ? Consequences.Reason.mayBeADate : own.telling.isTold ? .noYear : .said
                if input.isFactual { result.stays.append(item([reason])) } else { result.undecided.append(item([reason])) }
            } else {
                let reasons = misfits(own, old, now, new)
                if !reasons.isEmpty { result.needsAuthor.append(item(reasons)) } else if hasMoved { result.movesAlong.append(item([.distance])) }
            }
        }
        if let shift, let moved, !input.isFactual {
            result.answers = input.answers.map { answer in
                guard case .born(let item, let date, false, moved) = answer else { return answer }
                return .born(item, shift.moving(date), isReal: false, in: moved)
            }
        }
        return result
    }

    /// How far from the years of the story a number can be and still be taken for one.
    public static let yearsAround = 100

    /// Whether a number is near any year of its story world. Months, weekdays and decades always are.
    private func isNear(_ words: TimeExpression) -> Bool {
        guard let year = words.date?.year else { return true }
        return moments.contains { moment in
            guard moment.world == words.world, let days = moment.placement.days else { return false }
            return Days.civil(days.lowerBound).year - Self.yearsAround <= year && year <= Days.civil(days.upperBound).year + Self.yearsAround
        }
    }

    private func date(ofAnchor world: WorldID) -> StoryDate? {
        input.changes.anchors[world] ?? anchors[world].flatMap { self[$0]?.expression?.date }
    }

    /// Why these words would no longer be true. What didn't hold before is no news.
    private func misfits(_ own: TimeExpression, _ old: Moment, _ now: Moment, _ new: Timeline) -> [Consequences.Reason] {
        var reasons: [Consequences.Reason] = []
        if let date = own.date, let days = now.placement.days, old.placement != now.placement {
            if date.years == nil {
                let low = Days.civil(days.lowerBound)
                if let month = date.month, month != low.month || date.day ?? low.day != low.day { reasons.append(.date) }
            } else if !date.fits(days) {
                let low = Days.civil(days.lowerBound)
                let isLeapDay = date.month == 2 && date.day == 29 && low.month == 2 && low.day == 28
                reasons.append(isLeapDay ? .noSuchDay : .date)
            }
            if let weekday = date.weekday, days.count == 1, Days.weekday(days.lowerBound) != weekday { reasons.append(.weekday) }
        }
        guard let who = own.who, own.telling.isTold else { return reasons }
        if own.event == .born, reasons.isEmpty, let days = now.placement.days, let was = self[.birth(who)]?.placement.days,
           let birth = new[.birth(who)]?.placement.days, days.overlaps(was), !days.overlaps(birth) { reasons.append(.birth) }
        if let ages = own.ages {
            func fits(_ moment: Moment, _ timeline: Timeline) -> Bool {
                // A day of slack, because years are not equally long.
                guard let days = moment.placement.days, let birth = timeline[.birth(who)]?.placement.days else { return true }
                return TimelineBuilder.birth(ages, on: days.lowerBound - 1...days.upperBound + 1).overlaps(birth)
            }
            if new.input.changes.ages[own.id] != input.changes.ages[own.id] || fits(old, self) && !fits(now, new) { reasons.append(.age) }
        }
        return reasons
    }
}

extension Shift {
    /// The same date after the move, no more exact than it was.
    func moving(_ date: StoryDate) -> StoryDate {
        guard let year = date.year, let days = date.days else { return date }
        guard date.month != nil else { return StoryDate(year + years) }
        let moved = Days.civil(self(days).lowerBound)
        return StoryDate(moved.year, moved.month, date.day == nil ? nil : moved.day)
    }
}
