import Foundation

/// What renaming knows about one language. Another language is another value of this type, not more code.
/// Without one, everything in that language is put to the author.
public struct RenameLanguage: Sendable {
    /// The first part of the language tag, such as "en".
    public var code: String
    /// Names change their endings, as in Romanian "Martei". Nothing in such a language is ever sure.
    public var namesTakeEndings = false
    /// The endings that make a family of a surname, and the letters after which the second is used.
    public var plural: (usual: String, afterHiss: String, hisses: [String]) = ("", "", [])
    /// The article before a consonant and before a vowel, and beginnings of words that sound other than they look.
    public var articles: (consonant: String, vowel: String)?
    public var vowels = "", soundsLikeAVowel: [String] = [], soundsLikeAConsonant: [String] = []
    /// Words that make the name after them a thing: "aboard", "called".
    public var things: Set<String> = []
    /// Words before or after a name that tell its bearer from another one: "another Marta", "Marta the elder".
    public var tellsApart: Set<String> = []
    /// Words that can begin a sentence right before a name. After any other, the two may be one name: "Port Marta".
    public var openers: Set<String> = []
    public var numbers: Set<String> = [], letters: Set<String> = [], spelling: Set<String> = [], rhymes: Set<String> = []
    public var namesakes: Set<String> = [], and: Set<String> = []

    public init(code: String) { self.code = code }

    private static func list(_ words: String) -> Set<String> { Set(words.split(separator: " ").map(String.init)) }

    public static let english: RenameLanguage = {
        var result = RenameLanguage(code: "en")
        result.plural = ("s", "es", ["s", "x", "z", "ch", "sh"])
        result.articles = ("a", "an")
        result.vowels = "aeiou"
        result.soundsLikeAVowel = ["hon", "hour", "heir"]
        result.soundsLikeAConsonant = ["eu", "uni", "uri", "one", "ual"]
        result.things = list("aboard ship boat ferry schooner yacht tug barge steamer trawler brig frigate cutter launch engine locomotive "
            + "inn pub tavern hotel cafe café street road lane lake river mount island port cape hurricane storm song tune play "
            + "novel poem opera film painting statue horse mare dog cat cow called named christened "
            + "in reached sailed built boarded launched village town city film book")
        result.tellsApart = list("another other different second first old older elder young younger big little my your his her our their "
            + "senior junior sr jr ii iii iv")
        result.openers = list("a after all also although always and as at because before behind beside besides between both but by could dear did do "
            + "does even every finally for from had has have hello here hey hi how however if in inside instead is it later like maybe meanwhile "
            + "near neither never next no nor not nothing now of often oh on once only or other our outside over perhaps poor quite she he since so "
            + "some somehow sometimes soon still that then there though through thus to today tonight tomorrow too toward towards under unless until "
            + "was were what when whenever where whether which while who whom whose why will with without would yes yesterday yet you")
        result.numbers = list("one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen")
        result.letters = list("letter letters syllable syllables vowel vowels consonants")
        result.spelling = list("spell spells spelled spelt spelling anagram backwards")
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
