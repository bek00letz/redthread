/// The words that stand around a name in one language and aren't the name: titles, with whom each of them speaks of, and
/// words that only describe. The only place where that is written down: whoever looks for names, joins them, asks about
/// them or changes them goes by it, by way of `NameWords`.
struct TitleWords: Sendable {
    /// "Mr."
    var misters: Set<String> = []
    /// "Mrs.", and words such as "Frau" that have come to stand for any woman.
    var wives: Set<String> = []
    /// "Miss"
    var misses: Set<String> = []
    /// Others that only a man or only a woman has: "Uncle", "Duchess".
    var his: Set<String> = []
    var hers: Set<String> = []
    /// "Dr.", "Captain"
    var anyones: Set<String> = []
    /// "Old", "little": said of somebody, often to tell them from another with the same name.
    var telling: Set<String> = []
    /// "Poor", "dear": said of somebody, and never to tell them apart.
    var fond: Set<String> = []
    /// What can follow a name with an article before it: "the elder".
    var endings: Set<String> = []

    /// The titles.
    var all: Set<String> { misters.union(wives).union(misses).union(his).union(hers).union(anyones) }

    /// What any book may have, also from abroad: "Monsieur Dupont" in an English one.
    static let anywhere = TitleWords(
        misters: ["mr", "monsieur", "herr", "señor", "signor"],
        wives: ["mrs", "madame", "frau", "señora", "signora"],
        misses: ["miss", "mademoiselle"],
        his: [
            "sir", "lord", "master", "king", "prince", "duke", "count", "baron", "father", "brother", "uncle", "grandfather", "grandpa", "dad", "daddy", "papa",
        ],
        hers: [
            "ms", "madam", "lady", "dame", "mistress", "queen", "princess", "duchess", "countess", "baroness", "mother", "sister", "aunt", "auntie",
            "grandmother", "grandma", "granny", "mum", "mummy", "mom", "mama",
        ],
        anyones: [
            "mx", "dr", "prof", "st", "doctor", "professor", "reverend", "rev", "pastor", "saint", "judge", "president",
            "captain", "capt", "major", "colonel", "general", "lieutenant", "lt", "sergeant", "sgt", "corporal", "private",
            "commander", "admiral", "officer", "constable", "inspector", "detective", "sheriff", "cousin",
        ],
        telling: Set(LanguageRules.sides.keys), fond: ["poor", "dear", "dearest"],
        endings: Set(LanguageRules.comparatives.map { "the " + $0 })
    )

    /// What only counts in a book in that language. In another one "Don" is somebody's name, and "M." an initial.
    static let byLanguage: [String: TitleWords] = [
        "en": TitleWords(
            his: ["abbot", "friar", "squire"], hers: ["abbess", "midwife"],
            anyones: ["nurse", "magistrate", "commodore", "bishop", "canon", "cardinal", "mayor", "marshal", "vicar", "brigadier", "warden"],
            telling: ["wee"], fond: ["sweet", "darling"]
        ),
        "de": TitleWords(
            misters: ["herrn"], misses: ["fräulein"], his: ["onkel", "bruder", "pater"], hers: ["tante", "schwester"],
            anyones: ["pfarrer", "doktor", "kommissar", "hauptmann", "leutnant", "oberst", "meister"],
            telling: each(["alt", "jung", "klein", "groß", "gross"], ["e", "en", "er"]), fond: each(["arm", "lieb"], ["e", "en", "er"]),
            endings: each(["der ", "die ", "dem ", "den "], ["ältere", "älteren", "jüngere", "jüngeren", "alte", "alten", "junge", "jungen", "große", "großen", "kleine", "kleinen"])
        ),
        "fr": TitleWords(
            misters: ["m"], wives: ["mme"], misses: ["mlle"], his: ["père", "oncle", "abbé"], hers: ["tante", "soeur", "sœur"],
            anyones: ["docteur", "capitaine", "maître"],
            telling: ["vieux", "vieil", "vieille", "jeune", "petit", "petite", "grand", "grande"], fond: ["pauvre", "cher", "chère"],
            endings: each(["le ", "la "], ["jeune", "vieux", "vieille", "grand", "grande", "petit", "petite"]).union(["l’ancien", "l’ancienne", "l’aîné", "l’aînée"])
        ),
        "es": TitleWords(
            misses: ["señorita"], his: ["don", "doctor", "padre", "tío"], hers: ["doña", "doctora", "tía"], anyones: ["capitán"],
            telling: ["viejo", "vieja", "joven", "pequeño", "pequeña", "gran"], fond: ["pobre", "querido", "querida"],
            endings: each(["el ", "la "], ["viejo", "vieja", "joven", "mayor", "menor", "grande", "pequeño", "pequeña"])
        ),
        "it": TitleWords(
            misses: ["signorina"], his: ["don", "zio", "padre"], hers: ["donna", "dottoressa", "zia"], anyones: ["dottor", "capitano"],
            telling: ["vecchio", "vecchia", "giovane", "piccolo", "piccola", "grande"], fond: ["povero", "povera", "caro", "cara"],
            endings: each(["il ", "la "], ["vecchio", "vecchia", "giovane", "piccolo", "piccola", "grande"])
        ),
        "pt": TitleWords(
            misters: ["senhor"], wives: ["senhora"], his: ["dom", "doutor", "padre", "tio"], hers: ["dona", "doutora", "tia"], anyones: ["capitão"],
            telling: ["velho", "velha", "jovem", "pequeno", "pequena", "grande"], fond: ["pobre", "querido", "querida"],
            endings: each(["o ", "a "], ["velho", "velha", "jovem", "novo", "nova", "grande", "pequeno", "pequena"])
        ),
    ]

    /// "Alte", "alten" and so on.
    private static func each(_ beginnings: [String], _ endings: [String]) -> Set<String> { Set(beginnings.flatMap { beginning in endings.map { beginning + $0 } }) }

    static func of(_ language: String) -> TitleWords? { byLanguage[String(language.lowercased().prefix { $0 != "-" && $0 != "_" })] }

    /// All of them, for a word that is known to be a title where it stands.
    fileprivate static let every = [anywhere] + byLanguage.keys.sorted().map { byLanguage[$0]! }
}

extension LanguageRules {
    /// Words that stand before a name or in place of one, and so are never a first name, in whatever language.
    public static let titles = TitleWords.anywhere.all

    /// The same with those that only count in some languages.
    static func titles(in languages: some Sequence<String>) -> Set<String> {
        languages.reduce(into: titles) { all, language in
            all.formUnion(TitleWords.of(language)?.all ?? [])
        }
    }

    public static let misters = TitleWords.every.reduce(into: Set<String>()) { $0.formUnion($1.misters) }
    public static let wives = TitleWords.every.reduce(into: Set<String>()) { $0.formUnion($1.wives) }
    public static let misses = TitleWords.every.reduce(into: Set<String>()) { $0.formUnion($1.misses) }

    /// Those after which a husband's name is as usual as her own: "Mrs. John Vance", "Mme Jean Dupont".
    public static let titlesWithHisName: Set<String> = ["mrs", "madame", "mme"]

    /// "He" or "she", if a title is only for one of them. Nil for "Dr.", and for a word that is as often the other elsewhere.
    public static func pronoun(ofTitle title: String) -> String? { pronouns[title] }

    /// The first that says it: "Frau Doktor".
    public static func pronoun(ofTitles titles: some Sequence<String>) -> String? { titles.lazy.compactMap { pronouns[$0] }.first }

    private static let pronouns: [String: String] = {
        var his: Set<String> = [], hers: Set<String> = [], anyones: Set<String> = []
        for one in TitleWords.every {
            his.formUnion(one.misters.union(one.his))
            hers.formUnion(one.wives.union(one.misses).union(one.hers))
            anyones.formUnion(one.anyones)
        }
        // A woman is "Doctor" in English.
        return Dictionary(uniqueKeysWithValues: his.subtracting(hers).subtracting(anyones).map { ($0, "he") } + hers.subtracting(his).subtracting(anyones).map { ($0, "she") })
    }()
}
