import ProjectModel
import StoryMemory

/// What two people are to each other. The list is open: any other name is the author's own word, and the first one is that
/// to the second, as in "godfather". The names are in the author's file.
public struct Relation: OpenName {
    public let name: ExactString
    public init(name: ExactString) { self.name = name }

    public static let married: Relation = "married"
    public static let engaged: Relation = "engaged"
    /// The first one is the parent.
    public static let parent: Relation = "parent"
    public static let siblings: Relation = "siblings"
    /// Any other family: uncles, cousins, in-laws.
    public static let family: Relation = "family"
    public static let friends: Relation = "friends"
    /// The first one works for the second.
    public static let worksFor: Relation = "works-for"
    public static let enemies: Relation = "enemies"

    /// Two people are only one of these to each other. The others may be so besides.
    public var isFamily: Bool { [.married, .engaged, .parent, .siblings, .family].contains(self) }
    /// Whether it says the same from both ends.
    public var isMutual: Bool { [.married, .engaged, .siblings, .family, .friends, .enemies].contains(self) }
}

/// A word for what somebody is to somebody else, as rules, models and the author's file have it.
public struct TieWord: Hashable, Sendable {
    public var relation: Relation
    /// Whether the word is said of the second one of the relation: a daughter is not the parent.
    public var isOfSecond = false
    /// What the relation alone doesn't say, such as "uncle".
    public var word: String?

    private static let known: [String: TieWord] = {
        var all: [String: TieWord] = [:]
        func add(_ words: String, _ relation: Relation, isOfSecond: Bool = false, isKept: Bool = false) {
            for word in words.split(separator: ",").map(String.init) { all[word] = TieWord(relation: relation, isOfSecond: isOfSecond, word: isKept ? word : nil) }
        }
        add("married,wife,husband,spouse,widow,widower,married to", .married)
        add("engaged,fiancé,fiancée,fiance,fiancee,betrothed,engaged to", .engaged)
        add("parent,mother,father", .parent)
        add("child,daughter,son", .parent, isOfSecond: true)
        add("siblings,sibling,sister,brother,twin,half-sister,half-brother", .siblings)
        add("family,relative,relation,other family", .family)
        add("aunt,uncle,cousin,nephew,niece,grandmother,grandfather,grandson,granddaughter,grandparent,grandchild,stepmother,stepfather,stepson,"
            + "stepdaughter,stepsister,stepbrother,great-aunt,great-uncle", .family, isKept: true)
        add("friends,friend", .friends)
        add("enemies,enemy", .enemies)
        add("works-for,works for,employee,servant", .worksFor)
        add("employer,employs", .worksFor, isOfSecond: true)
        return all
    }()

    private init(relation: Relation, isOfSecond: Bool = false, word: String? = nil) {
        (self.relation, self.isOfSecond, self.word) = (relation, isOfSecond, word)
    }

    /// - Returns: nil for what can't be a word for it: nothing at all, or half a sentence.
    public init?(_ said: String) {
        let word = said.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ").trimmingCharacters(in: .punctuationCharacters)
        if let known = Self.known[word] { self = known; return }
        // "Mother-in-law" is not a mother.
        if word.hasSuffix("-in-law") || word.hasSuffix(" in law") { self.init(relation: .family, word: word); return }
        guard word.contains(where: \.isLetter), !word.contains(where: \.isNumber), word.count <= 40, word.split(separator: " ").count <= 4 else { return nil }
        self.init(relation: Relation(name: ExactString(word)))
    }

    /// Whether it is one of the list, and not a word of the book's own.
    public var isListed: Bool { relation.isMutual || [.parent, .worksFor].contains(relation) }
}

/// Two people, what they are to each other, and the words that say so.
public struct Tie: Hashable, Sendable {
    /// Where it comes from. The first one says it best.
    public enum Basis: Int, Hashable, Sendable, Comparable {
        /// The author said yes.
        case author
        /// The very name: "Mrs. John Vance".
        case name
        /// The story itself says it plainly in one place, and the rules understand it: "her brother Tobin".
        case words
        /// The book has such words in one place, but somebody says or writes them, or it is how they call each other: "her dear
        /// brother Tobin" may be a friend or an in-law.
        case said
        /// Each has somebody the other may be: her husband, and his wife.
        case halves
        /// A model says that these words say it.
        case model

        public static func < (one: Self, two: Self) -> Bool { one.rawValue < two.rawValue }
    }

    public var one: ItemID
    public var two: ItemID
    public var relation: Relation
    public var world: WorldID
    /// What the first one is to the second, if the relation doesn't say it: "uncle".
    public var word: String?
    /// Every place that says it, in reading order, or the two halves.
    public var quotes: [Passage]
    public var basis: Basis

    public init(_ one: ItemID, _ two: ItemID, _ relation: Relation, in world: WorldID, word: String? = nil, quotes: [Passage] = [], basis: Basis) {
        (self.one, self.two, self.relation, self.world, self.word, self.quotes, self.basis) = (one, two, relation, world, word, quotes, basis)
    }

    /// What is certain is shown. Everything else is only a question until the author says yes.
    public var isShown: Bool { basis <= .words }
    public var both: Set<ItemID> { [one, two] }

    /// Whether it says the same of the same two, whichever of them comes first where that doesn't matter.
    public func isSame(as other: Tie) -> Bool {
        world == other.world && relation == other.relation && (one == other.one && two == other.two || relation.isMutual && one == other.two && two == other.one)
    }

    /// Two that can't both be so: her brother here, and her cousin there.
    public func contradicts(_ other: Tie) -> Bool {
        world == other.world && both == other.both && relation.isFamily && other.relation.isFamily && !isSame(as: other)
    }
}

extension [Tie] {
    /// The same tie from several places is one tie with all their words. What contradicts another stands beside it.
    /// - Parameter order: the number of a passage's paragraph in the book.
    public static func joined(_ all: [Tie], in order: (Passage) -> Int) -> [Tie] {
        var result: [Tie] = []
        for tie in all {
            guard let index = result.firstIndex(where: tie.isSame) else { result.append(tie); continue }
            if result[index].word == nil, let word = tie.word { (result[index].one, result[index].two, result[index].word) = (tie.one, tie.two, word) }
            result[index].basis = Swift.min(result[index].basis, tie.basis)
            for quote in tie.quotes where !result[index].quotes.contains(where: { $0.block == quote.block && $0.range.overlaps(quote.range) }) { result[index].quotes.append(quote) }
        }
        return result.map { tie in
            var tie = tie
            tie.quotes.sort { (order($0), $0.range.lowerBound) < (order($1), $1.range.lowerBound) }
            return tie
        }
    }
}

/// What somebody is to another, as a card says it.
public struct Relative: Hashable, Sendable {
    /// "wife", "uncle", "employer"
    public var word: String
    /// Whether the word is said of the other one. If not, it says what this one is to them: "uncle of Mara".
    public var isOfOther = true
}
