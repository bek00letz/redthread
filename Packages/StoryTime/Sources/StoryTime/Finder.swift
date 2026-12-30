import ProjectModel
import StoryMemory

/// Finds what one paragraph says about time.
struct Finder {
    private struct Capture {
        var name: String
        var token: Int
        var value: Int
    }

    private struct Match {
        var rule: Int
        var captures: [Capture]
        var end: Int
        /// The words that carry the meaning. Whose age it is and what leads up to it are not among them.
        var first: Int
        var last: Int

        subscript(_ names: String...) -> Int? { captures.first { names.contains($0.name) }?.value }
    }

    private let text: String
    private let ready: ReadyLanguage
    private let tokens: Tokens
    private let section: SectionID
    private let world: WorldID
    private let block: BlockID
    private let tellings: [Telling]
    private var all: [Token] { tokens.all }
    /// Words that already mean a time. The "May" in "5 May" is nobody.
    private var taken: Set<Int> = []

    init(block: TextBlock, section: SectionID, world: WorldID, isAside: Bool, ready: ReadyLanguage, names: [Named]) {
        text = block.plainText
        self.ready = ready
        self.section = section
        self.world = world
        self.block = block.id
        tokens = Tokens(text, ready, names: names)
        tellings = Self.tellings(tokens.all, block.kind, isAside: isAside, ready)
    }

    // MARK: Who says it

    /// One for each word.
    private static func tellings(_ all: [Token], _ kind: BlockKind, isAside: Bool, _ ready: ReadyLanguage) -> [Telling] {
        let isWritten = isAside || [.letter, .quote, .epigraph].contains(kind)
        var result: [Telling] = [], start = 0, isDream = false
        while start < all.count {
            let end = all[start...].firstIndex { $0.sentence != all[start].sentence } ?? all.count
            let words = all[start..<end].filter { !$0.isName && !$0.isSpoken && (!$0.isCapitalised || $0.startsSentence) }
            func says(_ name: String) -> Bool { words.contains { ready.has(name, $0.key) } }
            // A dream, a tale or a memory goes on to the end of the paragraph.
            isDream = isDream || says("dream")
            // "Will" with a capital is somebody, or a question.
            let isCondition = words.contains { word in ready.value("condition", word.key).map { $0 == 0 || !word.isCapitalised } ?? false }
            let own: Telling = isDream || isCondition ? .imagined : says("reported") ? .spoken : isWritten ? .letter : says("remembered") ? .remembered : .narrated
            result += all[start..<end].map { $0.isSpoken || kind == .dialogue ? .spoken : own }
            start = end
        }
        return result
    }

    // MARK: Finding

    mutating func find() -> [TimeExpression] {
        var found: [(match: Match, expression: TimeExpression)] = []
        var numbers: [String: Int] = [:]
        var at = 0, free = 0
        while at < all.count {
            guard let match = matches(at: at, from: free).first(where: { self.meaning($0) != nil }), let meaning = self.meaning(match) else {
                at += 1
                continue
            }
            // "In the winter" gives way to "winter of 1911".
            let isPart = at + 1 <= match.last && (at + 1...match.last).contains { later in
                matches(at: later, from: free).contains { $0.end > match.end && $0.first <= match.last && self.meaning($0) != nil }
            }
            guard !isPart else {
                at += 1
                continue
            }
            let range = all[match.first].range.lowerBound..<all[match.last].range.upperBound
            let units = text.utf16
            let words = String(text[units.index(units.startIndex, offsetBy: range.lowerBound)..<units.index(units.startIndex, offsetBy: range.upperBound)])
            let number = numbers[words, default: 0]
            numbers[words] = number + 1
            let whom = who(match, meaning.value)
            let happened = event(match, meaning.value, after: found.last?.match.last)
            let kind = ready.rules[match.rule].kind
            let countsOn = kind == .laterThan || kind == .earlierThan
            found.append((match, TimeExpression(
                id: .init(block: block, words: ExactString(words), number: number), section: section, world: world,
                passage: Passage(block: block, range: range, quote: ExactString(words)),
                meaning: meaning.value, who: whom ?? happened?.who, event: happened?.event, telling: tellings[match.first],
                judgement: Judgement(meaning.isDoubtful ? .question : ready.rules[match.rule].found, []),
                mayBeHistory: isHistory(match.first), sentence: all[match.first].sentence,
                countsFromNext: false, countsFromWords: countsOn, countsFromNow: kind == .ago
            )))
            free = match.last + 1
            taken.formUnion(match.first...match.last)
            at = max(at + 1, free)
        }
        for index in found.indices.dropLast() where found[index].expression.countsFromWords {
            let next = found[index + 1]
            if next.match.first - found[index].match.last <= 2, next.expression.date?.years != nil {
                found[index].expression.countsFromWords = false
                found[index].expression.countsFromNext = true
            }
        }
        return found.map(\.expression)
    }

    /// Every pattern that fits at a word, the longest first. Words before `free` already mean something else.
    private func matches(at start: Int, from free: Int) -> [Match] {
        var candidates = ready.byWord[all[start].key] ?? []
        for name in openings(start) { candidates += ready.byClass[name] ?? [] }
        guard !candidates.isEmpty else { return [] }
        var result: [Match] = []
        for rule in Set(candidates).sorted() {
            var captures: [Capture] = []
            guard let end = follow(ready.rules[rule].pieces[...], at: start, from: start, .plain, &captures) else { continue }
            let meaningful = captures.filter { !["who", "whos", "whose", "people", "aged"].contains($0.name) }
            guard let first = meaningful.first?.token, let last = meaningful.last?.token, first >= free else { continue }
            result.append(Match(rule: rule, captures: captures, end: end, first: first, last: last))
        }
        return result.sorted { $0.end == $1.end ? $0.rule < $1.rule : $0.end > $1.end }
    }

    private func openings(_ index: Int) -> [String] {
        let token = all[index]
        var names = ready.opening(token.key)
        if token.number != nil { names += ["n", "day", "year", "years", "ordinal", "hour", "minute"] }
        if token.whom != nil { names += ["who", "whos"] }
        return names
    }

    /// Follows a pattern from a word on, and gives the word after it.
    private func follow(
        _ pieces: ArraySlice<ReadyLanguage.Piece>, at index: Int, from start: Int, _ join: ReadyLanguage.Join,
        _ captures: inout [Capture]
    ) -> Int? {
        // A comma that leads nowhere belongs to the sentence, not to the date.
        guard let piece = pieces.first else { return join == .plain ? index : nil }
        let rest = pieces.dropFirst(), count = captures.count
        switch piece.test {
        case .join(let next):
            if let end = follow(rest, at: index, from: start, next, &captures) { return end }
        case .start:
            if index < all.count, all[index].startsSentence { return follow(rest, at: index, from: start, join, &captures) }
        case .stop:
            if stops(index) { return follow(rest, at: index, from: start, join, &captures) }
        case .end:
            if stops(index) || !all[index].isName && ready.has("boundary", all[index].key) {
                return follow(rest, at: index, from: start, join, &captures)
            }
        case .class, .words:
            let isJoined = index == start && join == .plain || tokens.joins(index, join)
            if index < all.count, isJoined, index == start || !all[index - 1].hasOpenEnding {
                if case .class(let name) = piece.test {
                    if let value = self.value(name, index) {
                        captures.append(Capture(name: name, token: index, value: value))
                        if let end = follow(rest, at: index + 1, from: start, .plain, &captures) { return end }
                        captures.removeLast(captures.count - count)
                    }
                } else if case .words(let words) = piece.test, !all[index].isName, words.contains(all[index].key),
                          all[index].ending == nil {
                    if let end = follow(rest, at: index + 1, from: start, .plain, &captures) { return end }
                    captures.removeLast(captures.count - count)
                }
            }
        }
        return piece.isOptional ? follow(rest, at: index, from: start, join, &captures) : nil
    }

    private func stops(_ index: Int) -> Bool {
        index >= all.count || index > 0 && !tokens.joins(index) && all[index].gap.contains { !$0.isWhitespace }
    }

    private func value(_ name: String, _ index: Int) -> Int? {
        let token = all[index]
        func number(_ range: ClosedRange<Int>, _ kinds: Token.Number...) -> Int? {
            token.number.flatMap { range.contains($0) && kinds.contains(token.numberKind) && token.ending == nil && !token.isDecade ? $0 : nil }
        }
        switch name {
        case "n": return number(1...999, .digits, .words)
        case "day": return number(1...31, .digits, .ordinal)
        case "year": return token.numberKind == .digits && token.key.count != 4 ? nil : number(1000...2199, .digits, .words)
        case "years": return token.isDecade ? token.number : nil
        case "ordinal": return number(1...99, .ordinal)
        case "hour": return number(1...24, .digits, .words)
        case "minute": return token.key.count == 2 ? number(0...59, .digits) : nil
        case "who": return token.whom != nil && token.ending == nil ? 0 : nil
        case "whos": return token.whom != nil && token.ending.map { ready.has("is", $0) } == true ? 0 : nil
        default:
            guard !token.isName, token.ending == nil, let value = ready.value(name, token.key) else { return nil }
            return ready.language.capitalised.contains(name) && !token.isCapitalised ? nil : value
        }
    }

    // MARK: Meaning

    private func meaning(_ match: Match) -> (value: TimeMeaning, isDoubtful: Bool)? {
        func date(_ date: StoryDate) -> (TimeMeaning, Bool) { (.date(date), false) }
        func distance(isLater: Bool, amount: Int?) -> (TimeMeaning, Bool)? {
            guard let value = match["unit", "one", "many"] else { return nil }
            let (unit, times) = TimeLanguage.distance(value)
            return (.distance(Distance(amount.map { $0 * times }, unit, isLater: isLater, isRough: match["rough"] != nil)), false)
        }
        /// "Nine", "about nine" and "forties". A bare "one" is rarely an age.
        var ages: ClosedRange<Int>? {
            if let decade = match["decade"] { return decade...decade + 9 }
            guard let age = match["n"], (match["yearword"] == nil && match["aged"] == nil ? 2 : 1)...120 ~= age else { return nil }
            let slack = match["rough"] == nil ? 0 : max(1, age / 10)
            return age - slack...age + slack
        }
        // "Half a year later" leaves the amount open, because distances count in whole units.
        let amount = match["n"] ?? (match["one"] == nil || match["half"] != nil ? nil : 1)
        switch ready.rules[match.rule].kind {
        case .date:
            var result = StoryDate(month: match["month"], day: match["day"])
            result.years = (match["year"] ?? (match["bc"] == nil ? nil : match["n"])).map { year in
                match["bc"] == nil ? year...year : 1 - year...1 - year
            } ?? match["years"].map { $0...$0 + 9 }
            result.weekday = match["weekday"].flatMap(Weekday.init)
            result.season = match["season"].flatMap(Season.init)
            result.part = match["part"].flatMap(DayPart.init)
            return date(result)
        case .bareYear:
            // "In 1911 Harbour Road" is a house.
            let isHouse = (match.end..<match.end + 3).contains { index in
                index < all.count && (match.end...index).allSatisfy { tokens.joins($0) && all[$0].isCapitalised }
                    && ready.has("street", all[index].key)
            }
            return isHouse ? nil : match["year"].map { date(StoryDate($0)) }
        case .numericDate:
            let parts = match.captures.map(\.value)
            guard parts.count == 3, parts[0] <= 31, parts[1] <= 31, min(parts[0], parts[1]) <= 12 else { return nil }
            // "3/10/1987" is March in one country and October in another.
            if parts[0] != parts[1], max(parts[0], parts[1]) <= 12 { return date(StoryDate(parts[2])) }
            return date(StoryDate(parts[2], min(parts[0], parts[1]), max(parts[0], parts[1])))
        case .century: return match["ordinal"].map { date(StoryDate(years: ($0 - 1) * 100 + 1...$0 * 100)) }
        case .clock:
            guard let hour = match["hour"] else { return nil }
            let part = match["part"].flatMap(DayPart.init), isAfternoon = hour < 12 && (part == .afternoon || part == .evening)
            return date(StoryDate(minute: ((hour + (isAfternoon ? 12 : 0)) % 24) * 60 + (match["minute"] ?? 0)))
        case .later, .laterThan: return distance(isLater: true, amount: amount)
        case .earlier, .ago, .earlierThan: return distance(isLater: false, amount: amount)
        case .next: return match["one"] == nil ? (.distance(Distance(1, .day)), false) : distance(isLater: true, amount: 1)
        case .same:
            let date = StoryDate(season: match["season"].flatMap(Season.init), part: match["part"].flatMap(DayPart.init))
            let one = match["one"].map(TimeLanguage.distance)
            return one.map { $0.times == 1 } ?? true ? (.same(one?.unit, date), false) : nil
        case .age: return ages.map { (.age($0), false) }
        case .atAge: return ages.map { (.atAge($0), false) }
        // "At nine, Ada left" may be the hour.
        case .atAgeOrClock: return ages.map { (.atAge($0), $0.lowerBound <= 24) }
        }
    }

    private func isHistory(_ index: Int) -> Bool {
        all.contains { $0.sentence == all[index].sentence && !$0.isName && ready.has("history", $0.key) }
    }

    // MARK: Who

    private func who(_ match: Match, _ meaning: TimeMeaning) -> Who? {
        switch meaning {
        case .age, .atAge: break
        case .date, .distance, .same, .event: return nil
        }
        if let named = match.captures.first(where: { ["who", "whos", "whose"].contains($0.name) }) { return who(at: named.token) }
        // "At the age of nine": whoever the sentence is about, if it names one person.
        let sentence = all.indices.filter { all[$0].sentence == all[match.first].sentence && all[$0].isSpoken == all[match.first].isSpoken }
        let people = Set(sentence.filter { all[$0].whom != nil && all[$0].ending == nil }.map { who(at: $0) })
        return people.count == 1 ? people.first! : nil
    }

    /// Whom a name or a pronoun means. A pronoun counts only if the paragraph has spoken of one person so far.
    private func who(at index: Int) -> Who? {
        switch all[index].whom {
        case .person(let item): return .item(item)
        case .doubtful: return nil
        case .narrator: return tellings[index] == .spoken ? nil : .narrator(section)
        case .pronoun, nil: break
        }
        var people: Set<ItemID> = []
        for before in all.indices.prefix(index) where all[before].isSpoken == all[index].isSpoken {
            switch all[before].whom {
            case .person(let item): people.insert(item)
            case .doubtful: if !taken.contains(before) { return nil }
            case .pronoun, .narrator, nil:
                // "Her mother" is somebody else, but in "he was a man of forty" the man is still he.
                let isSomeoneElse = !all[before].isName && ready.has("other", all[before].key)
                if isSomeoneElse, before < 2 || !ready.has("being", all[before - 2].key) { return nil }
                // A word with a capital that the memory doesn't know may be someone too.
                let word = all[before]
                if word.isCapitalised, !word.startsSentence, !word.isName, word.whom == nil, !taken.contains(before) { return nil }
            }
        }
        return people.count == 1 ? .item(people.first!) : nil
    }

    /// What happened on a date, from the last verb before it in the same sentence.
    private func event(_ match: Match, _ meaning: TimeMeaning, after last: Int?) -> (event: TimeExpression.Event, who: Who?)? {
        guard case .date(let date) = meaning, date.years != nil || date.month != nil else { return nil }
        let sentence = all[match.first].sentence
        var verb = match.first - 1
        while verb >= 0, all[verb].sentence == sentence, verb > last ?? -1 {
            let word = all[verb]
            if !word.isName {
                let event: TimeExpression.Event? = ready.has("born", word.key) ? .born
                    : ready.has("left", word.key) ? .left : ready.has("arrived", word.key) ? .arrived : nil
                if let event { return (event, subject(of: verb, in: sentence, mustTouch: event != .born)) }
            }
            verb -= 1
        }
        return nil
    }

    private func subject(of verb: Int, in sentence: Int, mustTouch: Bool) -> Who? {
        var index = verb - 1, isTouching = true, found: Set<Who> = []
        while index >= 0, all[index].sentence == sentence {
            if all[index].whom != nil, all[index].ending == nil {
                guard let who = self.who(at: index) else { return nil }
                if isTouching { return who }
                if mustTouch { return nil }
                found.insert(who)
            } else if !all[index].isName, ready.has("other", all[index].key) || all[index].whom != nil {
                return nil
            } else if !ready.has("being", all[index].key) {
                isTouching = false
            }
            index -= 1
        }
        return found.count == 1 ? found.first : nil
    }
}

extension Token {
    /// "Ada's" cannot be followed by the rest of a pattern, except where a pattern asks for it.
    fileprivate var hasOpenEnding: Bool { ending != nil && whom == nil }
}
