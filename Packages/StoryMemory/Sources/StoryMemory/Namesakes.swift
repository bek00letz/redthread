import ProjectModel

/// Which of several with the same name a word beside it means.
public enum Side: Hashable, Sendable {
    /// "Old Tom", "the younger Mara"
    case elder, younger
    /// "Tom Marsh Sr." is the first, "Tom Marsh Jr." the second, and there may be a third.
    case numbered(Int)
    /// "His son Tom"
    case related(Relation)

    public enum Relation: Hashable, Sendable {
        case parent, grandparent, uncle, child, grandchild, nephew

        /// A father and his son are the same two people from either end. Two pairs that are not equally far apart are three.
        var distance: Int {
            switch self {
            case .parent, .child: 1
            case .grandparent, .grandchild: 2
            case .uncle, .nephew: 3
            }
        }
    }

    /// Older or younger, whatever else the word says.
    public var direction: Side {
        switch self {
        case .elder, .numbered(1), .related(.parent), .related(.grandparent), .related(.uncle): .elder
        case .younger, .numbered, .related: .younger
        }
    }
    var opposite: Side { direction == .elder ? .younger : .elder }
}

/// Several people or places with one name, and what the text and the author show of who is meant where.
public struct SharedName: Hashable, Sendable {
    public var people: [ItemID]
    /// Whoever goes by the bare name, because only the others are called something else. Places nobody speaks for are theirs.
    public var bare: ItemID?
    /// Holds the places of which nobody knows whom they mean, if there is nobody with the bare name.
    public var rest: ItemID?
    /// Whom words beside the name mean, such as "old".
    public var sides: [Side: ItemID] = [:]
    /// Those of whom only the author knows, and not the text.
    public var authors: Set<ItemID> = []
    /// Whom the name meant before a second one came into the story, and where that was.
    public var before: ItemID?
    public var opening: Mention.Spot?
    /// The words that brought somebody in: "his grandson Tom".
    public var introductions: [ItemID: Passage] = [:]

    /// Whoever had the card before there were several, or what is left of it.
    public var first: ItemID? { before ?? bare ?? rest }
    /// Everyone and everything this is about.
    public var all: [ItemID] { people + [rest].compactMap(\.self) }
}

/// The one rule for who is meant where several have the same name. The reading goes by it, and so does the list in which the
/// author tells them apart, so that what they see there is what they get.
///
/// What the author said counts for the bare name in the same scene, and then in the same chapter, as long as it is one
/// person there. What stands beside a name, such as "old", only counts for that place. Everything else stays open.
public struct Namesakes: Sendable {
    public struct Place: Sendable {
        public var spot: Mention.Spot
        public var section: SectionID
        /// What the words beside the name say.
        public var side: Side?
        /// Whom the author says it means, as a number among the people.
        public var settled: Int?
        /// Who alone is called this.
        public var shown: Int?

        public init(spot: Mention.Spot, section: SectionID, side: Side? = nil, settled: Int? = nil, shown: Int? = nil) {
            (self.spot, self.section, self.side, self.settled, self.shown) = (spot, section, side, settled, shown)
        }
    }

    public enum Guess: Hashable, Sendable {
        case settled(Int)
        /// Its own words say so.
        case shown(Int)
        /// Goes by what the author said nearby, or by who has the bare name.
        case near(Int)
        /// Only this one of them appears nearby.
        case alone(Int)
        case open

        public var person: Int? {
            switch self {
            case .settled(let one), .shown(let one), .near(let one), .alone(let one): one
            case .open: nil
            }
        }
    }

    public var bare: Int?
    public var sides: [Side: Int]
    public var before: Int?
    public var opening: Mention.Spot?

    public init(bare: Int?, sides: [Side: Int] = [:], before: Int? = nil, opening: Mention.Spot? = nil) {
        (self.bare, self.sides, self.before, self.opening) = (bare, sides, before, opening)
    }

    public init(_ name: SharedName) {
        func number(_ id: ItemID?) -> Int? { id.flatMap(name.people.firstIndex) }
        self.init(bare: number(name.bare), sides: name.sides.compactMapValues { number($0) }, before: number(name.before), opening: name.opening)
    }

    /// Whom the words beside the name mean.
    struct Sides {
        var known: [Side: Int]
        /// The author said that the same word means now one and now the other.
        var unsure: Set<Side> = []
        /// Everyone who is anywhere.
        var people: Set<Int>

        /// "Old Tom" is the only one of them who is older. "His nephew Tom" may be somebody else again, unless they are two.
        subscript(side: Side) -> Int? {
            if let one = known[side] { return one }
            guard !unsure.contains(side), side == side.direction || people.count == 2 else { return nil }
            let found = Set(known.filter { $0.key.direction == side.direction }.values)
            return found.count == 1 ? found.first : nil
        }
    }

    /// With what the author said of places with such a word.
    func sides(_ places: [Place], people: Int) -> Sides {
        var found = Sides(known: sides, people: Set(0..<people))
        // Whoever the author found to be somebody else everywhere is nobody any more.
        found.people = found.people.filter { one in
            one == 0 || one == bare || places.contains { $0.settled == one || $0.settled == nil && ($0.shown ?? $0.side.flatMap { found[$0] }) == one }
        }
        found.known = found.known.filter { found.people.contains($0.value) }
        for (side, places) in Dictionary(grouping: places.filter { $0.side != nil }, by: { $0.side! }) {
            let said = Set(places.compactMap(\.settled))
            if said.count == 1 { found.known[side] = said.first } else if said.count > 1 { (found.known[side], _) = (nil, found.unsure.insert(side)) }
        }
        // Of two, the other one is the other one.
        for side in [Side.elder, .younger] where found.people.count == 2 && found[side] == nil && !found.unsure.contains(where: { $0.direction == side }) {
            if let one = found[side.opposite] { found.known[side] = found.people.first { $0 != one } }
        }
        return found
    }

    public func guesses(_ places: [Place], people: Int) -> [Guess] {
        struct Signs { var said: Set<Int> = [], shown: Set<Int> = [] }
        let sides = sides(places, people: people), isAuthors = places.contains { $0.settled != nil }
        var scenes: [Int: Signs] = [:], chapters: [SectionID: Signs] = [:]
        for place in places {
            let shown = place.shown ?? place.side.flatMap { sides[$0] }
            if let one = place.settled, place.side == nil, place.shown == nil {
                scenes[place.spot.scene, default: Signs()].said.insert(one)
                chapters[place.section, default: Signs()].said.insert(one)
            } else if let one = place.settled ?? shown {
                scenes[place.spot.scene, default: Signs()].shown.insert(one)
                chapters[place.section, default: Signs()].shown.insert(one)
            }
        }
        return places.map { place in
            if let one = place.settled { return .settled(one) }
            if let one = place.shown ?? place.side.flatMap({ sides[$0] }) { return .shown(one) }
            let nearby = [scenes[place.spot.scene], chapters[place.section]].compactMap(\.self)
            if let said = nearby.first(where: { !$0.said.isEmpty })?.said { return said.count == 1 ? .near(said.first!) : .open }
            if let before, let opening, place.spot < opening { return .near(before) }
            // "Old Tom looked at Tom": next to somebody who is called something else, the bare name may be either.
            if let shown = nearby.first(where: { !$0.shown.isEmpty })?.shown { return bare == nil && shown.count == 1 ? .alone(shown.first!) : .open }
            return bare.map { isAuthors ? .near($0) : .alone($0) } ?? .open
        }
    }
}

// MARK: - What the text says

/// A word beside a name that tells whoever it is from another with the same one.
struct Mark: Sendable {
    enum Strength: Sendable {
        /// "Old Tom" may just be Tom.
        case weak
        /// "Tom Marsh Jr." needs a "Sr." to be one of two.
        case suffix
        /// "The younger Mara"
        case comparative
        /// "Tom and his grandson Tom"
        case relation
    }

    var side: Side
    var strength: Strength
    /// The name with these words. For a relation only the name.
    var words: ClosedRange<Int>
    var introduction: ClosedRange<Int>?
    /// "Also called Tom"
    var saysAlso = false
}

extension Forms {
    /// What the words beside a name say. Nil where they say nothing.
    func mark(_ hit: Hit) -> Mark? {
        let block = blocks[hit.block], words = block.words, first = hit.first, last = hit.last
        guard block.isEnglish else { return nil }
        func key(_ index: Int) -> String { words.indices.contains(index) ? words[index].key.lowercased() : "" }
        if first < last {
            if let side = LanguageRules.sides[key(first)] ?? LanguageRules.relations[key(first)].map(Side.related) { return Mark(side: side, strength: .weak, words: first...last) }
            if let side = LanguageRules.sideEndings[key(last)] { return Mark(side: side, strength: .suffix, words: first...last) }
        }
        var next = last + 1
        func follows() -> Bool { next < words.count && ["", ","].contains(words[next].gap.trimmingCharacters(in: .whitespaces)) && !words[next - 1].hasEnding }
        if follows() {
            let hasArticle = key(next) == "the"
            if hasArticle { next += 1 }
            if follows(), let side = LanguageRules.sideEndings[key(next)] ?? (hasArticle ? LanguageRules.sides[key(next)] : nil), hasArticle || LanguageRules.sideEndings[key(next)] != nil,
               !hasArticle || LanguageRules.comparatives.contains(key(next)) {
                return Mark(side: side, strength: hasArticle ? .comparative : .suffix, words: first...next)
            }
        }
        guard first > 0, words[first].continues(words[first - 1]) else { return nil }
        let isThe = key(first - 2) == "the" && words[first - 1].continues(words[first - 2])
        if let side = LanguageRules.sides[key(first - 1)] {
            if LanguageRules.comparatives.contains(key(first - 1)) { return isThe && !isMeasured(hit) ? Mark(side: side, strength: .comparative, words: (first - 2)...last) : nil }
            // "The old Tom would have laughed" is the same one, as he was.
            return LanguageRules.articles.contains(key(first - 2)) || LanguageRules.demonstratives.contains(key(first - 2)) ? nil : Mark(side: side, strength: .weak, words: (first - 1)...last)
        }
        return relation(hit)
    }

    /// "Tom taught his grandson Tom", and "Mara lived with her mother, also called Mara". Only where the other one is there too,
    /// because "her grandson Tom" by itself is how anybody comes into a story.
    private func relation(_ hit: Hit) -> Mark? {
        let words = blocks[hit.block].words
        func key(_ index: Int) -> String { words.indices.contains(index) ? words[index].key.lowercased() : "" }
        var at = hit.first - 1
        let saysAlso = LanguageRules.callingWords.contains(key(at)) && LanguageRules.alsoWords.contains(key(at - 1))
        if saysAlso { at -= 2 }
        guard at > 0, let relation = LanguageRules.relations[key(at)], words[at].isLowercase else { return nil }
        // "his little grandson", "Tom’s grandson"
        guard let owner = (max(0, at - 3)..<at).last(where: { LanguageRules.possessives.contains(key($0)) || words[$0].isPossessive }) else { return nil }
        return Mark(side: .related(relation), strength: .relation, words: hit.first...hit.last, introduction: owner...hit.last, saysAlso: saysAlso)
    }

    /// "The older Tom got, the less he said" compares him with himself.
    private func isMeasured(_ hit: Hit) -> Bool {
        let words = blocks[hit.block].words
        return words.indices.dropFirst(hit.last + 2).prefix { !words[$0].startsSentence(after: words[$0 - 1]) }.contains { index in
            words[index - 1].key.lowercased() == "the" && LanguageRules.isMeasure(words[index].key.lowercased())
        }
    }

    /// "The other Ann", with these words.
    func otherOne(_ hit: Hit) -> Hit? {
        let words = blocks[hit.block].words
        guard blocks[hit.block].isEnglish, hit.first > 0, words[hit.first].continues(words[hit.first - 1]),
              LanguageRules.markersBefore[words[hit.first - 1].key.lowercased()] != nil else { return nil }
        return Hit(block: hit.block, first: hit.first - 1, last: hit.last, isShouted: false)
    }

    /// Whether no sentence ends between two words of one paragraph.
    func areInOneSentence(_ one: Hit, _ two: Hit) -> Bool {
        guard one.block == two.block else { return false }
        let words = blocks[one.block].words, low = min(one.last, two.last), high = max(one.first, two.first)
        return low >= high || !((low + 1)...high).contains { index in
            words[index].gap.contains { ".!?\u{2028}".contains($0) } && !words[index - 1].isAbbreviation
        }
    }

    /// Whether this is only the plural of a name, as in "two Toms".
    func isOnlyCounted(_ form: Form) -> Bool {
        guard form.words.count == 1, let word = form.words.first, !form.hits.isEmpty,
              [1, 2].contains(where: { word.hasSuffix($0 == 1 ? "s" : "es") && self[String(word.dropLast($0))] != nil }) else { return false }
        return form.hits.allSatisfy { hit in
            hit.first > 0 && LanguageRules.countWords[blocks[hit.block].words[hit.first - 1].key.lowercased()] != nil
        }
    }

    /// How many there are at least, by the word these begin with: "three Toms", "the other Tom".
    func count(_ words: Hit) -> Int {
        let word = blocks[words.block].words[words.first].key.lowercased()
        return LanguageRules.countWords[word] ?? LanguageRules.markersBefore[word] ?? 1
    }

    /// "There were two Toms": where the text says outright that several have a name.
    func statements(about names: Set<String>) -> [Hit] {
        let plurals = Set(names.flatMap { [$0 + "s", $0 + "es"] })
        return indices.filter { blocks[$0].isEnglish }.flatMap { index in
            let words = blocks[index].words
            return words.indices.dropFirst().filter {
                plurals.contains(words[$0].key) && words[$0].continues(words[$0 - 1]) && LanguageRules.countWords[words[$0 - 1].key.lowercased()] != nil
            }.map { Hit(block: index, first: $0 - 1, last: $0, isShouted: false) }
        }
    }
}
