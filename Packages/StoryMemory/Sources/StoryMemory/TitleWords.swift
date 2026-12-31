/// The titles that stand before a name in one language, and whom each of them speaks of. The only place where that is
/// written down: whoever looks for names, joins them or asks about them goes by it.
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
        ]
    )

    /// What only counts in a book in that language. In another one "Don" is somebody's name, and "M." an initial.
    static let byLanguage: [String: TitleWords] = [
        "en": TitleWords(
            his: ["abbot", "friar", "squire"], hers: ["abbess", "midwife"],
            anyones: ["nurse", "magistrate", "commodore", "bishop", "canon", "cardinal", "mayor", "marshal", "vicar", "brigadier", "warden"]
        ),
        "de": TitleWords(
            misters: ["herrn"], misses: ["fräulein"], his: ["onkel", "bruder", "pater"], hers: ["tante", "schwester"],
            anyones: ["pfarrer", "doktor", "kommissar", "hauptmann", "leutnant", "oberst", "meister"]
        ),
        "fr": TitleWords(
            misters: ["m"], wives: ["mme"], misses: ["mlle"], his: ["père", "oncle", "abbé"], hers: ["tante", "soeur", "sœur"],
            anyones: ["docteur", "capitaine", "maître"]
        ),
        "es": TitleWords(misses: ["señorita"], his: ["don", "doctor", "padre", "tío"], hers: ["doña", "doctora", "tía"], anyones: ["capitán"]),
        "it": TitleWords(misses: ["signorina"], his: ["don", "zio", "padre"], hers: ["donna", "dottoressa", "zia"], anyones: ["dottor", "capitano"]),
        "pt": TitleWords(misters: ["senhor"], wives: ["senhora"], his: ["dom", "doutor", "padre", "tio"], hers: ["dona", "doutora", "tia"], anyones: ["capitão"]),
    ]

    /// All of them, for a word that is known to be a title where it stands.
    fileprivate static let every = [anywhere] + byLanguage.keys.sorted().map { byLanguage[$0]! }
}

extension LanguageRules {
    /// Words that stand before a name or in place of one, and so are never a first name, in whatever language.
    public static let titles = TitleWords.anywhere.all

    /// The same with those that only count in some languages.
    static func titles(in languages: some Sequence<String>) -> Set<String> {
        languages.reduce(into: titles) { all, language in
            all.formUnion(TitleWords.byLanguage[String(language.lowercased().prefix { $0 != "-" && $0 != "_" })]?.all ?? [])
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
