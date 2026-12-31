import ProjectModel

/// Which of two with the same name a word beside it means: "Old Tom", "the younger Mara", "Tom Marsh Jr."
public enum Side: Hashable, Sendable {
    case elder, younger

    var other: Side { self == .elder ? .younger : .elder }
}

/// Several people or places with one name, and what the text and the author show of who is meant where.
public struct SharedName: Hashable, Sendable {
    public var people: [ItemID]
    /// Whoever goes by the bare name, because only the others are called something else. Places nobody speaks for are theirs.
    public var bare: ItemID?
    /// Holds the places of which nobody knows whom they mean, if there is nobody with the bare name.
    public var rest: ItemID?
    /// Who "old" and "young" are.
    public var sides: [Side: ItemID] = [:]
    /// Whom the name meant before a second one came into the story, and where that was.
    public var before: ItemID?
    public var opening: Mention.Spot?
    /// The words that brought somebody in: "his grandson Tom".
    public var introductions: [ItemID: Passage] = [:]
    /// They only share a part of their names, such as Ann Lee and Ann Moe.
    public var hasFullerNames = false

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

    /// Who "old" and "young" are, once the author has said it of one place and of no other.
    func sides(_ places: [Place], people: Int) -> [Side: Int] {
        var known = sides
        for side in [Side.elder, .younger] {
            let said = Set(places.filter { $0.side == side }.compactMap(\.settled))
            if said.count == 1 { known[side] = said.first } else if said.count > 1 { known[side] = nil }
        }
        // Of two, the other one is the other one.
        for side in [Side.elder, .younger] where people == 2 && known[side] == nil && !places.contains(where: { $0.side == side && $0.settled != nil }) {
            if let one = known[side.other] { known[side] = 1 - one }
        }
        return known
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
            if !isAuthors, let before, let opening, place.spot < opening { return .near(before) }
            for signs in [scenes[place.spot.scene], chapters[place.section]] {
                guard let signs else { continue }
                if !signs.said.isEmpty { return signs.said.count == 1 ? .near(signs.said.first!) : .open }
                // "Old Tom looked at Tom": next to somebody who is called something else, the bare name may be either.
                if !signs.shown.isEmpty { return bare == nil && signs.shown.count == 1 ? .alone(signs.shown.first!) : .open }
            }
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
            if let side = LanguageRules.sides[key(first)] ?? LanguageRules.relations[key(first)] { return Mark(side: side, strength: .weak, words: first...last) }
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
        guard at > 0, let side = LanguageRules.relations[key(at)], words[at].isLowercase else { return nil }
        // "his little grandson", "Tom’s grandson"
        guard let owner = (max(0, at - 3)..<at).last(where: { LanguageRules.possessives.contains(key($0)) || words[$0].isPossessive }) else { return nil }
        return Mark(side: side, strength: .relation, words: hit.first...hit.last, introduction: owner...hit.last, saysAlso: saysAlso)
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
              LanguageRules.markersBefore.contains(words[hit.first - 1].key.lowercased()) else { return nil }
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
            hit.first > 0 && LanguageRules.countWords.contains(blocks[hit.block].words[hit.first - 1].key.lowercased())
        }
    }

    /// "There were two Toms": where the text says outright that several have a name.
    func statements(about names: Set<String>) -> [Hit] {
        let plurals = Set(names.flatMap { [$0 + "s", $0 + "es"] })
        return indices.filter { blocks[$0].isEnglish }.flatMap { index in
            let words = blocks[index].words
            return words.indices.dropFirst().filter {
                plurals.contains(words[$0].key) && words[$0].continues(words[$0 - 1]) && LanguageRules.countWords.contains(words[$0 - 1].key.lowercased())
            }.map { Hit(block: index, first: $0 - 1, last: $0, isShouted: false) }
        }
    }
}
