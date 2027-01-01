import Foundation
import StoryMemory

/// What renaming knows about one language. Another language is another value of this type, not more code.
/// Without one, everything in that language is put to the author.
public struct RenameLanguage: Sendable {
    /// The first part of the language tag, such as "en".
    public var code: String
    /// Names change their endings, as in Romanian "Martei". Nothing in such a language is ever sure.
    public var namesTakeEndings = false
    /// Words whose kind is known, to find out whether the tagger has data for this language. Without any, or with one
    /// wrong answer, nothing is sure unless the author points at it.
    public var knownAnswers: [KnownWord]
    /// The endings that make a family of a surname, and the letters after which the second is used.
    public var plural: (usual: String, afterHiss: String, hisses: [String]) = ("", "", [])
    /// The article before a consonant and before a vowel, and beginnings of words that sound other than they look.
    public var articles: (consonant: String, vowel: String)?
    public var vowels = "", soundsLikeAVowel: [String] = [], soundsLikeAConsonant: [String] = []
    /// Words that make the name after them a thing: "aboard", "called".
    public var things: Set<String> = []
    /// Words that make the name after them a place: "in", "left". "To" does so only after a word such as "went".
    public var beforePlaces: Set<String> = [], to: Set<String> = [], going: Set<String> = []
    /// Those of them that hardly ever stand before a person. After any of the others, such as "from", a name that shows itself
    /// as a person's all through the book is still that person.
    public var onlyBeforePlaces: Set<String> = []
    /// Words that say, not far from a name, that people live there or go there: "lived", "train".
    public var living: Set<String> = [], ways: Set<String> = []
    /// What "in" follows without going anywhere: "her disappointment in Marta".
    public var feltIn: Set<String> = []
    /// What only people do, right after a name or right before it: "Marta nodded", "cried Marta". And "herself", as in "Marta herself".
    public var onlyPeople: Set<String> = [], selves: Set<String> = []
    /// "My dear Marta," and the words before "dear" there.
    public var dear: Set<String> = [], dearTo: Set<String> = []
    /// Whom somebody may be beside a name: "her grandmother, Marta Vance," is a second one who had it first.
    public var relatives: Set<String> = []
    /// "Named after Marta Vance"
    public var naming: Set<String> = []
    /// "That", which also opens what somebody knows, as in "she knew that Marta slept". And "all", as in "all Marta's things".
    public var that: Set<String> = [], all: Set<String> = []
    /// What follows a name in short sentences that say nothing of a place. A name the Mac takes for one in any of them
    /// is a well-known place, such as "Paris" or "Florence".
    public var plainEndings: [String] = []
    /// Words that make "of" lead to a place: "the streets of Marta".
    public var partsOfPlaces: Set<String> = []
    /// "Is", as in "Marta is a village".
    public var being: Set<String> = []
    /// "Of", as in "Jack of all trades", and sayings with a name in them.
    public var of: Set<String> = [], sayings: [String] = []
    /// Words before or after a name that tell its bearer from another one: "another Marta", "Marta the elder".
    public var tellsApart: Set<String> = []
    /// Words that can begin a sentence right before a name. After any other, the two may be one name: "Port Marta".
    public var openers: Set<String> = []
    public var numbers: Set<String> = [], letters: Set<String> = [], spelling: Set<String> = [], beforeLetters: Set<String> = [], rhymes: Set<String> = []
    public var namesakes: Set<String> = [], and: Set<String> = []

    public init(code: String) {
        self.code = code
        knownAnswers = KnownWord.table[code] ?? []
    }

    private static func list(_ words: String) -> Set<String> { Set(words.split(separator: " ").map(String.init)) }

    public static let english: RenameLanguage = {
        var result = RenameLanguage(code: "en")
        let known = NameWords(in: ["en"])
        result.plural = ("s", "es", ["s", "x", "z", "ch", "sh"])
        result.articles = ("a", "an")
        result.vowels = "aeiou"
        result.soundsLikeAVowel = ["hon", "hour", "heir"]
        result.soundsLikeAConsonant = ["eu", "uni", "uri", "one", "ual"]
        result.things = list("aboard ship boat ferry schooner yacht tug barge steamer trawler brig frigate cutter launch engine locomotive "
            + "inn pub tavern hotel cafe café street road lane lake river mount island port cape hurricane storm song tune play "
            + "novel poem opera film painting statue horse mare dog cat cow called named christened "
            + "sailed built boarded launched village town city country county film book junction square bridge hill station farm bay avenue")
        result.beforePlaces = list("in into inside outside from left leave leaves leaving reach reached reaches reaching near towards toward through across "
            + "around via missed misses miss visit visited visits visiting entered beyond past throughout within cross crossed crosses crossing")
        result.to = ["to", "for"]
        result.going = list("go goes going gone went come comes coming came move moves moved moving return returned returning travel travelled traveled "
            + "travelling traveling drive drove driven driving ride rode fly flew flown flying sail sailed sailing walk walked run ran back way road "
            + "train bus ticket trip journey flight miles next headed heading set bound emigrated welcome home close sent")
        result.onlyBeforePlaces = list("in into inside outside through across around via entered throughout within cross crossed crosses crossing")
        result.living = list("live lives lived living born grew stay stays stayed staying house houses inn market mayor work works worked church school streets")
        result.ways = list("train bus ticket road trip journey flight miles ride rode drive drove fly flew sail sailed travel travelled traveled emigrated")
        result.feltIn = list("disappointment disappointed confidence faith trust trusted trusting confide confided confiding belief believe believed "
            + "perceive perceived perceiving")
        result.onlyPeople = list("said asked replied answered whispered murmured muttered shouted cried nodded shrugged sighed laughed smiled frowned blushed winced "
            + "grinned sobbed wept yawned blinked swallowed hesitated knelt gasped")
        result.selves = list("herself himself themselves")
        result.dear = known.fond
        result.dearTo = list("my our your")
        result.relatives = list("mother father sister brother aunt uncle cousin niece nephew grandmother grandfather grandma grandpa granny gran nan daughter son "
            + "granddaughter grandson wife husband widow widower ancestor ancestors godmother godfather stepmother stepfather namesake mum mom dad")
        result.naming = list("name names named naming call calls called calling christen christened")
        result.that = ["that"]
        result.all = ["all"]
        result.plainEndings = [" sat down.", " is small."]
        result.partsOfPlaces = list("streets street city town village port people north south east west outskirts map middle centre center heart edge "
            + "coast roofs harbour harbor mayor bishop king queen duke university county province")
        result.being = list("is was are were be been became becomes")
        result.of = ["of"]
        result.sayings = ["bob’s your uncle", "for pete’s sake", "tom dick and harry", "jack and jill", "every jack", "before you can say jack",
                          "robbing peter to pay paul", "rob peter to pay paul", "happy as larry", "the real mccoy", "even steven", "doubting thomas", "plain jane"]
        result.tellsApart = known.telling.union(list("another one other different second first my your his her our their "
            + "senior junior sr jr ii iii iv"))
        result.openers = list("a after all also although always and as at because before behind beside besides between both but by could dear dearest did do "
            + "does even every finally for from had has have hello here hey hi how however if in inside instead is it later like maybe meanwhile "
            + "near neither never next no nor not nothing now of often oh on once only or other our outside over perhaps poor quite she he since so "
            + "some somehow sometimes soon still that then there though through thus till to today tonight tomorrow too toward towards under unless until "
            + "was were what when whenever where whether which while who whom whose why will with without would yes yesterday yet you")
        result.numbers = list("one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen")
        result.letters = list("letter letters syllable syllables vowel vowels consonants")
        result.spelling = list("spell spells spelled spelt spelling anagram backwards")
        result.beforeLetters = list("a an one two double silent capital")
        result.rhymes = list("rhyme rhymes rhymed rhyming")
        result.namesakes = list("namesake namesakes nickname nicknamed initials monogram")
        result.and = list("and or")
        return result
    }()

    /// Languages known to change the names themselves. They have no words yet.
    public static let withEndings: [RenameLanguage] = ["ro", "ru", "de", "uk", "pl", "cs", "sk", "sr", "hr", "bg", "fi", "hu", "lt", "lv", "el", "tr", "la"].map {
        var result = RenameLanguage(code: $0)
        result.namesTakeEndings = true
        return result
    }

    static func code(_ tag: String) -> String {
        tag.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? ""
    }

    /// "Vances", "Joneses"
    func family(_ name: String) -> String {
        name + (plural.hisses.contains { name.lowercased().hasSuffix($0) } ? plural.afterHiss : plural.usual)
    }

    func startsWithAVowel(_ word: String) -> Bool {
        let word = word.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        if soundsLikeAVowel.contains(where: word.hasPrefix) { return true }
        guard let first = word.first, vowels.contains(first) else { return false }
        return !soundsLikeAConsonant.contains(where: word.hasPrefix)
    }
}
