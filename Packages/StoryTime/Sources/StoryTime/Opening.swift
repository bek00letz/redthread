import ProjectModel
import StoryMemory

/// What the beginning of a scene says about when it is.
///
/// A diary says it at the head of each entry ("3 May. Ulm."), a letter below its own, and a story in its first sentence
/// ("The next morning they left"). Only these places are read. What stands further in may be about any time.
struct Opening: Hashable, Sendable {
    enum When: Hashable, Sendable {
        case date(StoryDate)
        /// Counted from the scene before.
        case distance(Distance)
        /// The same day as the scene before. `isAfter` where the words also say that it is later on that day.
        case sameDay(isAfter: Bool)
        /// "Later", "Midnight" or "10 p. m." alone: after the scene before, and on the next day if that one was later in its own.
        case laterThatDay
        /// Later, and nobody says how much: "an hour later".
        case soon
    }

    /// Nil for what stands before the first scene.
    var scene: SceneID?
    var blocks: [BlockID]
    var when: When?
    /// The hour or the part of the day, where the head says one.
    var clock: ClosedRange<Int>?
    /// "Later" and a date at the head of an entry count from the entry before, and a sentence from where the scene before ended.
    var isHead = false
    var words: Passage?
    /// The expression the words are, if the timeline has one.
    var expression: TimeExpression.ID?
    /// What a title above it says. It counts only for what the text itself leaves open.
    var title: StoryDate?
    var titleStep: When?
    /// "Dr. Hale’s diary", in small letters. Whose papers these are, if a line above says so.
    var headline: String?
    /// The line names a kind of paper, such as a letter. Another line counts only when the book has it more than once.
    var isPaper = false
    /// "Dr. Hale’s diary, continued": it goes on from the scene before, if that is among the same papers.
    var continues: Passage?
    /// It tells of more than its first day, and the words don't say how much.
    var lasts = false
}

extension Opening {
    /// A head is no longer than this many lines and words.
    private static let lines = 8, words = 16, line = 30

    /// The scenes of a section that have been written, in order.
    static func read(_ section: ProjectSection, _ found: [TimeExpression], title: String, lapses: Set<BlockID>, finder: (TextBlock) -> Finder?) -> [Opening] {
        let byBlock = Dictionary(grouping: found, by: \.passage.block)
        var result: [Opening] = []
        /// Lines above the first scene, such as the heading of a letter, belong to it.
        var above: [TextBlock] = []
        for (id, blocks, name) in [(nil, section.opening, "")] + section.scenes.map({ (Optional($0.id), $0.blocks, $0.title.string) }) {
            let written = blocks.filter { $0.length > 0 }
            guard !written.isEmpty else { continue }
            if id == nil, !section.scenes.isEmpty, written.count <= lines, written.allSatisfy({ finder($0)?.isLine($0.kind) ?? false }) {
                above = written
                continue
            }
            var opening = Opening(scene: id, blocks: (above + written).map(\.id))
            opening.find(in: above + written, byBlock, finder)
            opening.lasts = opening.blocks.contains(where: lapses.contains)
            above = []
            for name in result.isEmpty ? [name, title] : [name] where !name.isEmpty && opening.title == nil && opening.titleStep == nil {
                opening.take(title: name, finder)
            }
            result.append(opening)
        }
        return result
    }

    private mutating func find(in blocks: [TextBlock], _ found: [BlockID: [TimeExpression]], _ finder: (TextBlock) -> Finder?) {
        for block in blocks.prefix(Self.lines) {
            guard let finder = finder(block) else { return }
            if finder.all.isEmpty { continue }
            let here = found[block.id] ?? []
            let isLine = finder.isLine(block.kind)
            if headline == nil, isLine {
                (headline, isPaper) = finder.headline()
                if let last = finder.all.last, finder.ready.has("continued", last.key) { continues = finder.passage(last.range) }
            }
            takeHead(finder, here, block)
            if when != nil { return }
            guard isLine else {
                if block.kind != .dialogue { takeSentence(finder, here, block) }
                return
            }
        }
    }

    /// "3 May. Ulm.", "25 September, 6 o’clock.", "Same day, later" or "Later", up to the first words that belong to a sentence.
    private mutating func takeHead(_ finder: Finder, _ found: [TimeExpression], _ block: TextBlock) {
        let all = finder.all, head = finder.head()
        guard let last = head.last else { return }
        let reach = 0..<all[last].range.upperBound
        let times = found.filter { reach.contains($0.passage.range.lowerBound) && $0.otherUse == nil }
        func first(_ test: (StoryDate) -> Bool) -> TimeExpression? { times.first { $0.date.map(test) ?? false } }
        // "Later" and "Midnight" stand alone here. In a sentence they would say nothing by themselves.
        let later = head.first { index in ["later", "part"].contains { finder.ready.has($0, all[index].key) } && !all[index].isSpoken && block.kind != .sceneHeading }
            ?? head.first { finder.ready.has("later", all[$0].key) && !all[$0].isSpoken }
        let hour = first { $0.minute != nil } ?? first { $0.part != nil }
        // "Night" above a scene of a script is only its light.
        let mayBeClock = block.kind != .sceneHeading && head.first.map { !all[$0].isSpoken } ?? false
        if let time = first({ $0.month != nil && $0.day != nil }) ?? first({ $0.years != nil }) ?? first({ $0.month != nil }) ?? first({ $0.weekday != nil }) {
            take(.date(time.date!), time)
        } else if let time = times.first(where: { if case .distance(let distance) = $0.meaning { !$0.countsFromWords && distance.amount != nil } else { false } }),
                  case .distance(let distance) = time.meaning {
            take(.distance(distance), time)
        } else if let time = times.first(where: { $0.isSame(.day) && !finder.isNow($0) }) {
            take(.sameDay(isAfter: true), time)
        } else if let time = (0..<last + 1).lazy.compactMap(finder.soon).first {
            (when, words) = (.soon, finder.passage(time))
        } else if let later {
            (when, words) = (.laterThatDay, finder.passage(all[later].range))
        } else if mayBeClock, let hour {
            take(.laterThatDay, hour)
        }
        guard when != nil else { return }
        isHead = true
        // Midnight is at both ends of a day, and "before morning" is none of its hours.
        if let hour, hour.date?.minute != nil {
            clock = hour.date?.clock
        } else if let part = head.first(where: { finder.ready.has("part", all[$0].key) }), part == head[0] || !["before", "after"].contains(where: { finder.ready.has($0, all[part - 1].key) }) {
            clock = StoryDate(part: finder.ready.value("part", all[part].key).flatMap(DayPart.init)).clock
        }
    }

    private mutating func take(_ when: When, _ time: TimeExpression) {
        (self.when, words, expression) = (when, time.passage, time.isUnread ? nil : time.id)
    }

    /// "The next morning they left." Only what is told as happening, in the first sentence.
    private mutating func takeSentence(_ finder: Finder, _ found: [TimeExpression], _ block: TextBlock) {
        let all = finder.all
        for index in all.indices where all[index].sentence == 0 && !all[index].isSpoken && finder.tellings[index] != .imagined {
            guard !finder.isPlanned(index) else { return }
            // "At the end of a fortnight" leads in to it too.
            let isLeading = index <= 3 || index <= 6 && all[..<index].allSatisfy { finder.ready.has("headWord", $0.key) }
            if let words = finder.soon(at: index) {
                (when, self.words) = (.soon, finder.passage(words))
                return
            }
            guard let time = found.first(where: { $0.passage.range.lowerBound == all[index].range.lowerBound }), !time.isUnread,
                  time.judgement.certainty == .likely, !time.countsFromWords, !time.countsFromNext, !time.countsFromNow
            else { continue }
            switch time.meaning {
            case .distance(let distance):
                // "The next day" may stand anywhere, and "two years later" in the middle of a sentence may be about something else.
                guard isLeading || distance == Distance(1, .day) else { continue }
                take(distance.amount == nil && distance.isLater ? .soon : .distance(distance), time)
            case .same(let unit, let date):
                guard !finder.isNow(time), unit == .day || date.part != nil else { continue }
                let isLate = [.evening, .night, .midnight].contains(date.part)
                take(.sameDay(isAfter: isLate), time)
                clock = isLate ? nil : date.clock
            case .date(let date):
                guard isLeading, time.event != .born, date.years != nil || date.month != nil && date.day != nil else { continue }
                take(.date(date), time)
            case .age, .atAge, .event: continue
            }
            return
        }
    }

    /// A title has no paragraph, so its words are on no timeline.
    private mutating func take(title: String, _ finder: (TextBlock) -> Finder?) {
        let block = TextBlock(id: blocks[0], kind: .heading, text: ExactString(title))
        guard var reader = finder(block) else { return }
        var own = Opening(scene: scene, blocks: blocks)
        own.takeHead(reader, reader.read(), block)
        switch own.when {
        case .date(let date): self.title = date.weekday == nil || date.month != nil ? date : nil
        case .distance, .soon: titleStep = own.when
        case .sameDay, .laterThatDay, nil: break
        }
        if headline == nil { (headline, isPaper) = reader.headline() }
    }
}

extension Finder {
    /// Marks the date above an entry, "3 May. Ulm.", wherever in a scene the entry begins.
    func markHead(_ found: inout [TimeExpression]) {
        guard let last = head().last else { return }
        for index in found.indices where found[index].passage.range.upperBound <= all[last].range.upperBound && !found[index].isUnread {
            guard let date = found[index].date, date.month != nil && date.day != nil || date.years != nil else { continue }
            found[index].isHead = true
            // It belongs to no sentence, so nobody says or dreams it. Letters in a book often stand in quotation marks.
            found[index].telling = all[0].isSpoken || found[index].telling == .letter ? .letter : .narrated
            return
        }
    }

    /// The first words of a paragraph that are a head and no sentence: "3 May. Ulm." of "3 May. Ulm. We left early."
    /// Empty when it begins with a sentence.
    fileprivate func head() -> [Int] {
        var result: [Int] = [], start = 0
        while start < all.count, result.count < 30 {
            var end = start + 1
            while end < all.count, all[end].sentence == all[start].sentence, !isSetApart(end) { end += 1 }
            guard end - start <= 16, (start..<end).allSatisfy(isInHead) else { break }
            result += start..<end
            start = end
        }
        return result
    }

    /// "3 May—We left": a dash or a colon ends a head, but not the colon of "8:35".
    private func isSetApart(_ index: Int) -> Bool {
        all[index].gap.contains { "—–|\u{2028}\n".contains($0) } || all[index].gap.contains(":") && all[index].gap != ":"
    }

    private func isInHead(_ index: Int) -> Bool {
        let token = all[index]
        return token.isName || token.isCapitalised || token.number != nil || token.key.count == 1 && token.key != "i"
            || ["headWord", "month", "weekday", "season", "part", "next", "later", "paper", "unit", "oclock", "halfDay", "century", "few", "short"].contains { ready.has($0, token.key) }
    }

    /// A line above the text, such as "Dr. Hale’s diary", "(Never sent.)" or "My dear Ada,", and no sentence of it.
    func isLine(_ kind: BlockKind) -> Bool {
        if [.heading, .sceneHeading].contains(kind) || all.isEmpty { return true }
        guard all.count <= 30, kind != .dialogue else { return false }
        let bare = text.filter { !$0.isWhitespace && !"“”\"*_—–-".contains($0) }
        return head().count == all.count || bare.first == "(" && bare.last == ")" || all.count <= 8 && bare.last == ","
            || ready.has("paper", all[0].key) && !all[0].isSpoken
    }

    /// The line without its times, and whether it names a kind of paper.
    func headline() -> (String?, Bool) {
        let words = all.filter { $0.number == nil && !ready.has("headWord", $0.key) && !ready.has("month", $0.key) }
        // What somebody says is no line above anything.
        guard let first = words.first, !first.isSpoken || !all[0].isSpoken else { return (nil, false) }
        return (words.map(\.key).joined(separator: " "), words.contains { ready.has("paper", $0.lastKey) })
    }

    fileprivate func passage(_ range: Range<Int>) -> Passage {
        Passage(block: block, range: range, quote: ExactString(text.words(at: range)))
    }

    private func index(of time: TimeExpression) -> Int? { all.firstIndex { $0.range.lowerBound == time.passage.range.lowerBound } }

    /// "This morning" is the morning of the day it is told on.
    fileprivate func isNow(_ time: TimeExpression) -> Bool { index(of: time).map { ready.value("that", all[$0].key) == 1 } ?? false }

    /// "He meant to leave …", "she said that …": what follows need not have happened then. In "“No,” she said the next day" it did.
    fileprivate func isPlanned(_ index: Int) -> Bool {
        let word = all[index]
        return !word.isName && (ready.has("plan", word.key) && !(word.key == "may" && word.isCapitalised) || ready.has("reported", word.key) && !(index > 0 && all[index - 1].isSpoken))
    }
}

extension TimeExpression {
    fileprivate func isSame(_ unit: Distance.Unit) -> Bool {
        if case .same(let own, _) = meaning { own == unit } else { false }
    }
}

extension StoryDate {
    /// The minutes of the day it can be. Nil where the words don't tell one day from the next.
    fileprivate var clock: ClosedRange<Int>? {
        if let minute { return minute...minute }
        return switch part {
        case .dawn: 240...480
        case .morning: 240...720
        case .noon: 720...720
        case .afternoon: 721...1140
        case .evening: 1020...1439
        case .night: 1080...1439
        case .midnight, nil: nil
        }
    }
}
