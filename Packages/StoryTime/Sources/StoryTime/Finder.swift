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

    let text: String
    let ready: ReadyLanguage
    private let tokens: Tokens
    private let section: SectionID
    private let world: WorldID
    let block: BlockID
    let tellings: [Telling]
    var all: [Token] { tokens.all }
    /// Words that already mean a time. The "May" in "5 May" is nobody.
    private var taken: Set<Int> = []
    /// How often the same words were found so far.
    private var numbers: [ExactString: Int] = [:]

    init(block: TextBlock, section: SectionID, world: WorldID, isAside: Bool, ready: ReadyLanguage, names: [Named]) {
        text = block.plainText
        self.ready = ready
        self.section = section
        self.world = world
        self.block = block.id
        tokens = Tokens(block.textToRead, ready, names: names)
        tellings = Self.tellings(tokens.all, block.kind, isAside: isAside, ready)
    }

    // MARK: Who says it

    /// One for each word.
    static func tellings(_ all: [Token], _ kind: BlockKind, isAside: Bool, _ ready: ReadyLanguage) -> [Telling] {
        let isWritten = isAside || [.letter, .quote, .epigraph].contains(kind)
        var result: [Telling] = [], start = 0, isDream = false
        while start < all.count {
            let end = all[start...].firstIndex { $0.sentence != all[start].sentence } ?? all.count
            let words = all[start..<end].filter { !$0.isName && !$0.isSpoken && (!$0.isCapitalised || $0.startsSentence) }
            func says(_ name: String) -> Bool { words.contains { ready.has(name, $0.key) } }
            // A dream, a tale or a memory goes on to the end of the paragraph.
            isDream = isDream || says("dream") && !says("nobody")
            // "Will" with a capital is somebody, or a question.
            let isCondition = words.contains { word in ready.value("condition", word.key).map { $0 == 0 || !word.isCapitalised } ?? false }
            let own: Telling = isDream || isCondition ? .imagined : says("reported") ? .spoken : isWritten ? .letter : says("remembered") ? .remembered : .narrated
            result += all[start..<end].map { $0.isSpoken || kind == .dialogue ? .spoken : own }
            start = end
        }
        return result
    }

    // MARK: Finding

    /// Everything about time, in reading order, with what could be a date and was not understood.
    mutating func read() -> [TimeExpression] {
        (find() + unread()).sorted { $0.passage.range.lowerBound < $1.passage.range.lowerBound }
    }

    private mutating func find() -> [TimeExpression] {
        var found: [(match: Match, expression: TimeExpression)] = []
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
            let whom = who(match, meaning.value)
            let happened = event(match, meaning.value, after: found.last?.match.last)
            let kind = ready.rules[match.rule].kind
            let countsOn = kind == .laterThan || kind == .earlierThan
            found.append((match, TimeExpression(
                id: id(range), section: section, world: world, passage: passage(range),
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

    private func passage(_ range: Range<Int>) -> Passage {
        Passage(block: block, range: range, quote: ExactString(text.words(at: range)))
    }

    private mutating func id(_ range: Range<Int>) -> TimeExpression.ID {
        let words = ExactString(text.words(at: range)), number = numbers[words, default: 0]
        numbers[words] = number + 1
        return .init(block: block, words: words, number: number)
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

    /// Whether it tells of more than a day and no rule can say how much: "They stayed for a week." Only after `read`.
    var tellsOfDays: Bool {
        all.indices.contains { !taken.contains($0) && !all[$0].isSpoken && !all[$0].isName && ready.has("lapse", all[$0].key) }
    }

    /// "Not long after this", "an hour later": words that say something comes soon after, and not how many days.
    func soon(at index: Int) -> Range<Int>? {
        matches(at: index, from: 0).first { ready.rules[$0.rule].kind == .soon }.map { all[index].range.lowerBound..<all[$0.last].range.upperBound }
    }

    private func openings(_ index: Int) -> [String] {
        let token = all[index]
        var names = ready.opening(token.key)
        if token.number != nil { names += ["n", "day", "year", "years", "ordinal", "hour", "minute"] }
        if token.isDecade { names.append("decade") }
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
        case .uncounted:
            if index >= all.count || !tokens.joins(index) || all[index].isCapitalised || !ready.isCounted(all[index].key) {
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
        case "years": return token.isDecade ? token.number.flatMap { $0 >= 1000 ? $0 : nil } : nil
        case "decade" where token.isDecade: return token.number.flatMap { $0 < 100 ? $0 : nil }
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
        let counts = match.captures.filter { $0.name == "n" }
        func distance(isLater: Bool) -> (TimeMeaning, Bool)? {
            guard let value = match["unit", "one", "many"] else { return nil }
            let (unit, times) = TimeLanguage.distance(value)
            let one = match.captures.first { $0.name == "one" }, first = one.map { (1, $0.token) } ?? counts.first.map { ($0.value, $0.token) }
            var result = Distance(first.map { $0.0 * times }, unit, isLater: isLater, isRough: match["rough", "so"] != nil)
            if let half = match.captures.first(where: { $0.name == "half" }) {
                // "Half a year later" leaves the amount open. "A year and a half later" is a year and some months.
                result = first.flatMap { half.token > $0.1 ? result.andAHalf(of: times) : nil } ?? Distance(nil, unit, isLater: isLater)
            } else if let first, let last = counts.last, last.token > first.1 {
                guard last.value > first.0 else { return nil }
                result.upTo = last.value * times
            }
            return (.distance(result), false)
        }
        /// "Nine", "about nine" and "forties". A bare "one" is rarely an age.
        var ages: ClosedRange<Int>? {
            if let decade = match["decade"] { return decade...decade + 9 }
            guard let age = match["n"], (match["yearword"] == nil && match["aged"] == nil ? 2 : 1)...120 ~= age else { return nil }
            let slack = match["rough"] == nil ? 0 : max(1, age / 10), most = counts.last?.value ?? age
            return age...120 ~= most ? age - slack...most + slack : nil
        }
        switch ready.rules[match.rule].kind {
        case .date:
            var result = StoryDate(month: match["month"], day: match["day"])
            result.years = (match["year"] ?? (match["bc"] == nil ? nil : match["n"])).map { year in
                match["bc"] == nil ? year...year : 1 - year...1 - year
            } ?? match["years"].map { $0...$0 + 9 }
            result.decade = match["decade"]
            result.weekday = match["weekday"].flatMap(Weekday.init)
            result.season = match["season"].flatMap(Season.init)
            result.part = match["part"].flatMap(DayPart.init)
            return date(result)
        case .bareYear:
            return isHouse(match.last) || otherUse(match.last) != nil ? nil : match["year"].map { date(StoryDate($0)) }
        case .numericDate:
            let parts = match.captures.map(\.value)
            guard parts.count == 3, parts[0] <= 31, parts[1] <= 31, min(parts[0], parts[1]) <= 12 else { return nil }
            // "3/10/1987" is March in one country and October in another.
            if parts[0] != parts[1], max(parts[0], parts[1]) <= 12 { return date(StoryDate(parts[2])) }
            return date(StoryDate(parts[2], min(parts[0], parts[1]), max(parts[0], parts[1])))
        case .century: return match["ordinal"].map { date(StoryDate(years: ($0 - 1) * 100 + 1...$0 * 100)) }
        case .clock:
            guard var hour = match["hour"] else { return nil }
            if let half = match["halfDay", "halfDayLetter"], hour <= 12 {
                hour = hour % 12 + half
            } else if let part = match["part"].flatMap(DayPart.init), hour < 12,
                      part == .afternoon || part == .evening || part == .night && hour > 5 {
                hour += 12
            }
            return date(StoryDate(minute: hour % 24 * 60 + (match["minute"] ?? 0)))
        // Only says that a scene comes after the one before. See `Opening`.
        case .soon: return nil
        case .later, .laterThan: return distance(isLater: true)
        case .earlier, .ago, .earlierThan: return distance(isLater: false)
        // "The following Tuesday" is within a week.
        case .next where match["weekday"] != nil: return (.distance(Distance(1, upTo: 7, .day)), false)
        case .next: return match["one"] == nil ? (.distance(Distance(1, .day)), false) : distance(isLater: true)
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

    // MARK: What was not understood

    /// Every number that looks like a year, and every month, weekday and decade, that no rule took.
    private mutating func unread() -> [TimeExpression] {
        var result: [TimeExpression] = []
        func isYear(_ word: String) -> Bool { word.utf8.count == 4 && word.utf8.allSatisfy { (48...57).contains($0) } && word.first != "0" }
        for index in all.indices where !taken.contains(index) {
            let token = all[index]
            var date = StoryDate(), use: OtherUse?
            if token.isName {
                // "The Lock 1911", if the memory knows it.
                guard let word = Words.read(text.words(at: token.range)).first(where: { isYear($0.key) }), let year = Int(word.key) else { continue }
                (date, use) = (StoryDate(year), .name)
            } else if isYear(token.key), let year = Int(token.key) {
                (date, use) = (StoryDate(year), otherUse(index))
            } else if token.numberKind == .words, let year = token.number, (1000...2199).contains(year) {
                (date, use) = (StoryDate(year), otherUse(index))
            } else if token.key.count == 2, token.number != nil, token.numberKind == .digits, let sign = token.gap.last, "'’‘".contains(sign) {
                date.decade = token.number! / 10 * 10
            } else if token.whom == nil, let month = named("month", index) {
                date.month = month
            } else if token.whom == nil, let weekday = named("weekday", index) {
                date.weekday = Weekday(rawValue: weekday)
            } else if let decade = value("decade", index), (max(0, index - 2)..<index).contains(where: {
                all[$0].sentence == token.sentence && ready.has("article", all[$0].key)
            }) {
                date.decade = decade
            } else {
                continue
            }
            result.append(TimeExpression(
                id: id(token.range), section: section, world: world, passage: passage(token.range), meaning: .date(date),
                telling: tellings[index], judgement: Judgement(.question, []), mayBeHistory: isHistory(index), otherUse: use, isUnread: true,
                sentence: token.sentence, countsFromNext: false, countsFromWords: false, countsFromNow: false
            ))
        }
        return result
    }

    /// A month or a weekday, with or without an ending. "May I" and "March on" are neither.
    private func named(_ name: String, _ index: Int) -> Int? {
        let token = all[index]
        guard token.isCapitalised, !(token.startsSentence && ready.has("alsoAVerb", token.key)) else { return nil }
        return ready.value(name, token.key)
    }

    /// What a number clearly is instead of a year. After "in", "by" and the like only money and measures are clear:
    /// "by 2040 people had forgotten" may be either.
    private func otherUse(_ index: Int) -> OtherUse? {
        let token = all[index], before = token.gap.last { !$0.isWhitespace }
        let rest = text.utf16.dropFirst(token.range.upperBound).prefix(2).compactMap { Unicode.Scalar($0).map(Character.init) }
        if before.map({ "$£€".contains($0) }) ?? false || rest.first == "€" || rest.count == 2 && rest[0].isWhitespace && rest[1] == "€" { return .money }
        if rest.first.map({ "%°".contains($0) }) ?? false || isDecimal(index) { return .amount }
        if token.gap.last == "#" { return .label }
        let last = tokens.joins(index) ? all[index - 1] : nil, next = tokens.joins(index + 1) && !all[index + 1].isName ? all[index + 1].key : ""
        if ready.has("currency", next) { return .money }
        if ready.has("measure", next) { return .amount }
        // "No. 1911", where the stop shortens a word.
        if index > 0, ready.value("label", all[index - 1].key) == 1, token.gap.first == "." { return .label }
        if let last, !last.isName {
            if ready.has("whenWord", last.key) { return nil }
            if ready.has("label", last.key) { return .label }
            if ready.has("paid", last.key) { return .money }
        }
        if isHouse(index) { return .house }
        return ready.has("counted", next) || ready.has("unit", next) ? .amount : nil
    }

    /// "1911 Harbour Road"
    private func isHouse(_ number: Int) -> Bool {
        let first = number + 1
        return (first..<first + 3).contains { index in
            index < all.count && (first...index).allSatisfy { tokens.joins($0) && all[$0].isCapitalised } && ready.has("street", all[index].lastKey)
        }
    }

    /// "1911.5" and "3.1911", but not "3.4.1911".
    private func isDecimal(_ index: Int) -> Bool {
        func isPoint(_ index: Int) -> Bool {
            index > 0 && index < all.count && all[index].gap == "." && [index - 1, index].allSatisfy { all[$0].key.allSatisfy(\.isNumber) }
        }
        return isPoint(index) != isPoint(index + 1) && !isPoint(index - 1) && !isPoint(index + 2)
    }

    // MARK: Who

    private func who(_ match: Match, _ meaning: TimeMeaning) -> Who? {
        switch meaning {
        case .age, .atAge: break
        case .date, .distance, .same, .event: return nil
        }
        if let named = match.captures.first(where: { ["who", "whos", "whose"].contains($0.name) }) { return who(at: named.token) }
        // "At the age of nine": whoever the sentence is about, if it names one person and no stranger comes before.
        let sentence = all.indices.filter { all[$0].sentence == all[match.first].sentence && all[$0].isSpoken == all[match.first].isSpoken }
        guard !sentence.contains(where: { $0 < match.first && isSomeoneElse($0) }) else { return nil }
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
            if case .person(let item) = all[before].whom { people.insert(item) } else if isSomeoneElse(before) { return nil }
        }
        return people.count == 1 ? .item(people.first!) : nil
    }

    /// Whether a word may be a person that nobody has identified.
    private func isSomeoneElse(_ index: Int) -> Bool {
        let word = all[index]
        guard !word.isName, !taken.contains(index) else { return false }
        switch word.whom {
        case .doubtful: return true
        case .person, .pronoun, .narrator: return false
        // "Her mother" is somebody else, but in "he was a man of forty" the man is still he. A word with a capital
        // that the memory doesn't know may be someone too.
        case nil where ready.has("other", word.key): return index < 2 || !ready.has("being", all[index - 2].key)
        case nil: return word.isCapitalised && !word.startsSentence
        }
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
                if event == .born {
                    // Who gives birth is not who is born.
                    return (.born, ready.value("born", word.key) == 0 ? subject(of: verb, in: sentence, mustTouch: false) : nil)
                }
                if let event { return isJourney(verb, until: match.first) ? (event, subject(of: verb, in: sentence, mustTouch: true)) : nil }
            }
            verb -= 1
        }
        return nil
    }

    /// "Reached Ulm on 3 April" and "left for Ulm" are journeys. In "reached for the lamp", "left the door open" and
    /// "landed a blow" something else stands between the verb and the date. Verbs that do nothing but travel may
    /// name any place: "arrived at the camp".
    private func isJourney(_ verb: Int, until date: Int) -> Bool {
        let between = verb + 1..<date, word = all[verb].key
        let onlyTravels = (ready.value("left", word) ?? ready.value("arrived", word)) == 1
        if onlyTravels, (2...4).contains(between.count), ready.has("toPlace", all[verb + 1].key),
           between.dropFirst().allSatisfy({ tokens.joins($0) && isNobody($0) && !ready.has("anyOne", all[$0].key) }) { return true }
        return between.allSatisfy { index in
            isNobody(index) && (all[index].isName || all[index].isCapitalised || ready.has("onTheWay", all[index].key))
        }
    }

    /// Whether a word is not known to be somebody. A name of unknown kind counts like one the memory has never seen.
    private func isNobody(_ index: Int) -> Bool { all[index].whom == nil || all[index].mayBePlace }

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
