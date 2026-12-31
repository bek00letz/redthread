import Foundation

/// Checks every answer against what the author said, and keeps only what holds.
struct Sorter {
    let told: Told
    /// In the order they were told.
    private(set) var scenes: [IdeaReading.Scene] = []
    /// What happens in the part being read. Those that belong together become one scene.
    private(set) var events: [IdeaReading.Scene] = []
    private(set) var gaps: [IdeaReading.Gap] = []
    private(set) var dropped: [String] = []
    private var things: [KnownCard.Kind: [IdeaReading.Card]] = [:]

    init(told: Told) { self.told = told }

    func cards(_ kind: KnownCard.Kind) -> [IdeaReading.Card] { things[kind] ?? [] }

    mutating func add(_ found: [IdeaAnswer.Thing], _ kind: KnownCard.Kind, from part: Range<Int>) {
        var here: Set<String> = []
        for thing in found {
            var own = valid(thing.pieces, part)
            // Someone in every single piece says nothing about any of them.
            if own.count == part.count { own = [] }
            // The model may write "the baker" where the author said "this baker", so the first word may differ.
            let shorter = Told.words(in: thing.words).dropFirst().map(\.plain).joined(separator: " ")
            var spots = told.places(of: thing.words, in: Set(part))
            if spots.isEmpty, shorter.count >= 3 { spots = told.places(of: shorter, in: Set(part)) }
            if kind == .person { spots = spots.filter(told.isSomebody).map(told.withHonorific) }
            guard let title = spots.first(where: { own.contains(told.piece(at: $0)) }) ?? spots.first else {
                dropped.append("\(kind.rawValue): \(thing.words)")
                continue
            }
            let named = Set(spots.map(told.piece(at:))), name = Told.plain(told.said(title))
            if let old = things[kind]?.firstIndex(where: { Told.plain(told.said($0.title)) == name }) {
                things[kind]![old].named.formUnion(named)
                things[kind]![old].thought.formUnion(own.subtracting(named))
                if !here.insert(name).inserted { gaps.append(.init(piece: told.piece(at: title), kind: .oneOrTwo)) }
            } else {
                here.insert(name)
                things[kind, default: []].append(.init(title: title, named: named, thought: own.subtracting(named)))
            }
        }
    }

    /// The people and places found in this part, as the author wrote them.
    func titles(in part: Range<Int>) -> [String] {
        var titles: [String] = []
        for card in cards(.person) + cards(.place) where part.contains(told.piece(at: card.title)) {
            if !titles.contains(told.said(card.title)) { titles.append(told.said(card.title)) }
        }
        return titles
    }

    /// Takes away the cards the model does not stand by when asked about each word. A card needs both answers.
    mutating func settle(_ kinds: [String: IdeaAnswer.Kind]) {
        for (listed, right) in [(KnownCard.Kind.person, IdeaAnswer.Kind.person), (.place, .place)] {
            things[listed]?.removeAll { card in
                let title = told.said(card.title), isWrong = kinds[title].map { $0 != right } ?? false
                if isWrong { dropped.append("\(listed.rawValue): \(title)") }
                return isWrong
            }
        }
    }

    mutating func add(events found: [IdeaAnswer.Thing], from part: Range<Int>) {
        // A piece belongs to one event, the first that asks for it.
        var taken: Set<Int> = []
        for event in found {
            var own = valid(event.pieces, part)
            // The model often copies the words well and gets the numbers wrong. Words can be checked, so they win.
            if told.phrase(like: event.words, in: own) == nil, let found = told.phrase(like: event.words, in: Set(part), atLeast: 3) {
                own = Set(part.filter { told.pieces[$0].overlaps(found) })
            }
            own = own.subtracting(taken).filter { !told.isAboutTheForm($0) }
            guard !own.isEmpty else {
                dropped.append("event: \(event.words)")
                continue
            }
            taken.formUnion(own)
            let title = told.title(like: event.words, in: own)
            if title.isOpening { dropped.append("title: \(event.words)") }
            events.append(.init(title: title.range, titleGoesOn: title.goesOn, hasOpeningWordsAsTitle: title.isOpening, pieces: own, order: .asTold))
        }
        events.sort { $0.pieces.min()! < $1.pieces.min()! }
    }

    /// Puts "Her granddaughter" and "Pim" on one card where the author said "Her granddaughter Pim", and asks where
    /// there was a comma, or where the same words stand beside two names.
    mutating func joinDescriptions(_ kind: KnownCard.Kind) -> [(Int, Int)] {
        var cards = things[kind] ?? [], questions: [(Int, Int)] = []
        let told = told
        func beside(_ one: IdeaReading.Card, _ other: IdeaReading.Card) -> Told.Beside? {
            let others = told.places(of: told.said(other.title))
            for spot in told.places(of: told.said(one.title)) {
                for other in others { if let beside = told.beside(spot, other) { return beside } }
            }
            return nil
        }
        for one in cards.indices.reversed() where !told.isName(cards[one].title) {
            var beside = cards.indices.filter { told.isName(cards[$0].title) }.compactMap { other in beside(cards[one], cards[other]).map { (other, $0) } }
            // A workshop and the street it is in are often said side by side too.
            if kind == .place { beside.removeAll { $0.1 == .comma } }
            // Beside "Bastian Orr" is also beside "Bastian". The longer name is the one that was said there.
            if let longest = beside.max(by: { told.said(cards[$0.0].title).count < told.said(cards[$1.0].title).count }) {
                let name = told.said(cards[longest.0].title)
                beside.removeAll { $0.0 != longest.0 && Told.plain(name).hasPrefix(Told.plain(told.said(cards[$0.0].title)) + " ") }
            }
            if beside.count == 1, beside[0].1 == .together {
                let other = beside[0].0
                cards[other].named.formUnion(cards[one].named)
                cards[other].thought = cards[other].thought.union(cards[one].thought).subtracting(cards[other].named)
                cards.remove(at: one)
                questions = questions.map { ($0.0 > one ? $0.0 - 1 : $0.0, $0.1 > one ? $0.1 - 1 : $0.1) }
            } else { questions += beside.map { (min(one, $0.0), max(one, $0.0)) } }
        }
        things[kind] = cards
        return questions
    }

    /// The model sometimes lists a hotel among the people too.
    mutating func dropPlacesAmongPeople() {
        let places = Set(cards(.place).map { Told.plain(told.said($0.title)) })
        things[.person]?.removeAll { places.contains(Told.plain(told.said($0.title))) }
    }

    /// "Lots of weather" says what something is like, and without a verb nothing happens. With nobody and no place in
    /// it, an idea is a mood, and has no scenes. Where the Mac cannot tell, nothing is dropped: one scene too many can
    /// be seen and thrown away, and a lost one cannot.
    mutating func dropMoods(_ facts: WordFacts) {
        if let verbs = facts.verbs {
            // Somebody or a place in it speaks for a scene too, since the tagger misses verbs in dictated text.
            let named = (cards(.person) + cards(.place)).reduce(into: Set<Int>()) { $0.formUnion($1.named) }
            let active = named.union(verbs.map { verb in
                let start = String.Index(utf16Offset: verb, in: told.text)
                return told.piece(at: start..<start)
            })
            scenes.removeAll { $0.pieces.isDisjoint(with: active) }
        }
        guard cards(.person).isEmpty, cards(.place).isEmpty, let language = facts.language, Told.known.contains(language) else { return }
        scenes.removeAll { !told.hasSomebodyIn($0.pieces) }
    }

    /// Only events told one after the other are joined.
    mutating func join(_ runs: [[Int]]) {
        var joined: [IdeaReading.Scene] = [], home: [Int: Int] = [:]
        for (number, run) in runs.enumerated() { for event in run where home[event - 1] == nil { home[event - 1] = number } }
        for (index, event) in events.enumerated() {
            if index > 0, let mine = home[index], mine == home[index - 1] {
                joined[joined.count - 1].pieces.formUnion(event.pieces)
                if joined.last!.hasOpeningWordsAsTitle, !event.hasOpeningWordsAsTitle {
                    let pieces = joined.last!.pieces
                    joined[joined.count - 1] = event
                    joined[joined.count - 1].pieces = pieces
                }
            } else { joined.append(event) }
        }
        events = joined
    }

    mutating func closePart() {
        scenes += events
        events = []
    }

    mutating func add(open found: [IdeaAnswer.Thing], from part: Range<Int>) {
        for thing in found {
            guard let place = told.phrase(like: thing.words, in: valid(thing.pieces, part)) else {
                dropped.append("open: \(thing.words)")
                continue
            }
            gaps.append(.init(piece: told.piece(at: place), kind: .open))
        }
    }

    func words(of pieces: Set<Int>) -> String { told.passages(pieces).joined(separator: " … ") }

    /// The pieces of a scene, with the one just before it if that is in no scene. "Oh, and before that" may be there.
    func near(_ scene: IdeaReading.Scene) -> Set<Int> {
        let before = scene.pieces.min()! - 1
        return before < 0 || scenes.contains { $0.pieces.contains(before) } ? scene.pieces : scene.pieces.union([before])
    }

    /// Scenes stay where they were told. One moves only if the author's own words say so. Asked for the order,
    /// Apple's model mostly guessed, so plain code looks for the words.
    func ordered() -> [IdeaReading.Scene] {
        var line: [Int] = [], end: [Int] = [], result = scenes, justMoved = false
        for index in scenes.indices {
            let cue = OrderWords.cue(in: told, near(scenes[index]))
            result[index].order = cue.map { $0.when == .unclear ? .unsure : .said($0.words) } ?? (justMoved ? .unsure : .asTold)
            // After a scene that jumped back, nobody can tell whether the next one goes on from there.
            justMoved = false
            switch cue?.when {
            case .first: line.insert(index, at: 0)
            case .last: end.append(index)
            case .earlier where index > 0:
                line.insert(index, at: line.firstIndex(of: index - 1) ?? line.count)
                justMoved = true
            default: line.append(index)
            }
        }
        return (line + end).map { result[$0] }
    }

    /// Numbers that belong to this part, counted from 0.
    private func valid(_ numbers: [Int], _ part: Range<Int>) -> Set<Int> {
        Set(numbers.map { $0 - 1 + part.lowerBound }.filter(part.contains))
    }
}
