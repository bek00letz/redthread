import Foundation

/// The parts of a person's name: "Miss Lizzy Bennet" is a title, a first name and a family name.
public struct PersonName: Hashable, Sendable {
    /// In lower case, like the names: "miss".
    public var titles: [String]
    /// What they are called themselves, if the name says so.
    public var first: String?
    public var family: String?
    /// The first name of her husband, if hers is his with a title before it: "Mrs. John Vance". She has one of her own, and
    /// this name doesn't say it.
    public var husband: String?
    /// The only word there is, if nothing shows whether it is their own or their family's: "Lucas".
    public var only: String?

    /// - Parameter titleWords: what counts as a title in the book, from its `StoryRecord`.
    /// - Returns: nil for what is no name, such as "her father".
    public init?(_ written: String, titleWords: Set<String> = LanguageRules.titles) {
        guard var form = Form(written: written), form.form == .name else { return nil }
        form.titleWords = titleWords
        var words = form.core.map { $0.lowercased() }
        titles = form.titles
        // "The Right Honourable Lady Catherine de Bourgh"
        while let rank = words.dropLast().lastIndex(where: LanguageRules.ranks.contains) {
            titles.append(words[rank])
            words.removeSubrange(...rank)
        }
        guard let word = words.first else { return nil }
        if words.count > 1, LanguageRules.particles.contains(word) {
            family = words.last
        } else if words.count > 1 {
            (first, family) = (word, words.last)
            if !LanguageRules.wives.isDisjoint(with: titles) || titles.contains("lady"), LanguageRules.pronoun(ofFirstName: word) == "he" { (first, husband) = (nil, word) }
        } else if titles.contains(where: LanguageRules.ranks.contains) || titles.last.map({ LanguageRules.isFirst(word, after: $0) }) ?? false {
            // "Sir William" goes with a first name, "Mr. Lucas" with the other.
            first = word
        } else if titles.isEmpty {
            only = word
        } else {
            family = word
        }
    }

    /// Whether they are spoken of by a rank, so that nobody who isn't close calls them by their bare name.
    public var hasRank: Bool { titles.contains(where: LanguageRules.ranks.contains) }
}

extension LanguageRules {
    public static func fullNames(behind short: String) -> Set<String> { fullNames[short] ?? [] }

    /// Titles that go before a first name, and that whoever is only "Mr." or "Miss" doesn't have.
    static let ranks: Set<String> = ["sir", "dame", "lady", "lord", "king", "queen", "prince", "princess", "saint", "st"]

    /// Titles that go with a family name. "Colonel Fitzwilliam" is no Fitzwilliam Darcy.
    static let familyTitles: Set<String> = ["mr", "mrs", "herr", "herrn", "frau", "major", "colonel", "general", "lieutenant", "lt", "professor", "prof", "judge", "president"]

    /// Titles that nobody puts before a family name.
    static let kinTitles: Set<String> = [
        "brother", "sister", "uncle", "aunt", "auntie", "cousin", "grandfather", "grandmother", "grandpa", "grandma", "granny",
    ]

    /// "Miss Lydia" and "Uncle Tom", but "Mr. James" and "Miss James". Nobody's family is called Lizzy.
    static func isFirst(_ word: String, after title: String) -> Bool {
        if familyTitles.contains(title) { return false }
        return kinTitles.contains(title) || fullNames[word] != nil || title == "miss" && firstNames[word] == "she"
    }

    /// Small words that begin a family name: "Miss de Bourgh".
    static let particles: Set<String> = ["de", "du", "des", "del", "della", "di", "da", "la", "le", "van", "von", "der", "den", "ter", "ten", "af", "av", "zu"]

    /// The pronoun somebody with this first name most likely goes by, for when a book hasn't shown it. Only names that are
    /// hardly ever the other.
    public static func pronoun(ofFirstName name: String) -> String? { firstNames[name] }

    static let firstNames: [String: String] = {
        let she = """
            abigail ada adelaide adele agatha agnes alice amelia amy ann anna anne annie arabella augusta barbara beatrice becky bella bertha bess betsy betty \
            bridget caroline catherine cecilia cecily celia charlotte clara clarissa constance cora daisy deborah diana dora dorothea dorothy edith eleanor \
            eliza elizabeth ellen elinor elsie emily emma esther ethel eva eve fanny flora florence frances georgiana gertrude grace greta hannah harriet \
            helen helena henrietta hester ida irene isabel isabella jane janet jenny jessica joan josephine judith julia juliet kate katherine kitty laura \
            lavinia letitia lizzie lizzy louisa louise lucy lydia mabel margaret maria marianne marie martha mary matilda mildred minnie miriam molly nancy \
            natasha nell nellie nora olga olive olivia patricia penelope philippa phoebe polly priscilla prudence rachel rebecca rosalind rosamond ruth sally \
            sarah sophia sophie sonia susan susanna sybil sylvia tatiana teresa theresa ursula victoria viola wilhelmina winifred
            """
        let he = """
            abraham adam adrian albert alexander alfred ambrose andrew anthony archibald arthur augustus basil benjamin bernard bertram charles christopher \
            clement cuthbert daniel david dmitri edgar edmund edward edwin ernest eugene felix ferdinand francis frank franklin frederick geoffrey george \
            gerald gilbert godfrey gregory guy harold harry henry herbert horace hubert hugh humphrey isaac ivan jack jacob james jasper jeremy jim joe john \
            jonathan joseph joshua julian lawrence leonard leopold lewis louis luke mark martin matthew maurice maximilian michael miles nathaniel nicholas \
            nikolai oliver oscar oswald patrick paul percy peter philip ralph raymond reginald richard robert roderick roger roland rupert samuel sebastian \
            septimus sidney silas simon stephen steven theodore thomas timothy tobias tom victor vincent vladimir walter wilfred william
            """
        func list(_ names: String, _ pronoun: String) -> [(String, String)] { names.split(whereSeparator: \.isWhitespace).map { (String($0), pronoun) } }
        return Dictionary(list(she, "she") + list(he, "he"), uniquingKeysWith: { first, _ in first })
    }()

    /// Whether two first names may be one person's because a language knows the one as a short form of the other, or both of a third.
    public static func areKnownForms(_ one: String, _ two: String) -> Bool {
        guard one != two else { return false }
        let first = fullNames[one] ?? [], second = fullNames[two] ?? []
        return first.contains(two) || second.contains(one) || !first.isDisjoint(with: second)
    }

    /// The full names behind a short one. Names cross borders, so there is one table for all languages. Short forms that
    /// are as often names of their own, such as "Rose" or "Marie", are left out.

    static let fullNames: [String: Set<String>] = """
        lizzy lizzie liz lizbeth eliza elsie betty betsy betsey bess bessie libby elspeth lisbeth: elizabeth elisabeth; beth: elizabeth elisabeth bethany; lisa liesl lisl: elizabeth elisabeth; \
        kitty kate katie katy kat kathy cathy cat kit: catherine katherine katharine kathryn kathleen; katya katyusha: ekaterina yekaterina katerina; \
        maggie meg peggy peg madge margie daisy greta gretchen gretel: margaret margarete margarethe margareta; rita: margarita margherita; \
        molly polly moll mollie mamie: mary; masha mashenka: maria marya mariya; mimi: maria miriam; \
        annie nan nancy nanny: ann anne anna; anya anechka annushka: anna; \
        nell nellie nelly: eleanor elinor ellen helen helena; nora: eleanor elinor honora; lena: helena magdalena; lenchen: helene; \
        jenny jennie jen: jennifer jane janet; janie jeannie: jane jean; \
        sally sadie: sarah sara; hetty hettie: henrietta hester harriet; harriet hattie: henrietta harriet; etta: henrietta; \
        fanny fannie frannie fran: frances francesca; franny: frances; \
        becky becca: rebecca; susie susy sue suky sukey: susan susanna susannah; tess tessa tessie: theresa teresa; terry: theresa teresa terence; \
        winnie: winifred edwina; freddie freddy fred: frederick frederic alfred winifred; millie milly: mildred millicent emily amelia camilla; \
        minnie: wilhelmina minerva; mina: wilhelmina; pippa: philippa; gussie: augusta augustus; dolly dora dot dottie: dorothy dorothea theodora; \
        effie: euphemia; flo flossie florrie: florence; gertie trudy: gertrude; hilly: hilary; issy izzy: isabel isabella isobel; \
        bella belle: isabella arabella annabella; bell: isabel isabella; tilly tillie tilda mattie matty: matilda mathilda martha; \
        lottie lotte charley charlie: charlotte charles; lou: louisa louise louis; lulu: louisa louise lucy; connie: constance; \
        cissy cissie cis: cecily cecilia; josie: josephine; jo: josephine joanna; vicky vickie: victoria; vinnie: lavinia; \
        phemie: euphemia; prue: prudence; pam: pamela; penny: penelope; sandy: alexander alexandra; allie ally: alice alison; \
        natasha: natalia natalya; sonya sonia: sofia sofya sophia; dunya dunechka: avdotya; tanya: tatiana tatyana; grushenka: agrafena; \
        georgie georgy: george georgiana georgina; bertie: albert herbert bertram robert; bert: albert herbert bertram robert hubert; \
        bill billy will willie willy: william; wills: william; bob bobby rob robbie robin: robert; dick dickie dicky rick ricky richie: richard; \
        jack johnny jackie: john; jock: john; jim jimmy jimmie jem jemmy jamie: james; jimbo: james; joe joey: joseph; \
        tom tommy: thomas; tim timmy: timothy; ted teddy ned neddy eddie eddy ed: edward edmund edwin edgar; teddie: edward theodore; theo: theodore theobald; \
        harry hal hank: henry harold; hodge: roger; charlie chuck chas: charles; frank frankie: francis franklin; \
        sam sammy: samuel samson samantha; dan danny: daniel; dave davy davie: david; ben benny benjy: benjamin benedict; \
        mike mick mickey micky mickie: michael; nick nicky: nicholas nicolas; pete: peter; phil pip: philip phillip; \
        steve stevie: stephen steven; tony: anthony antony; toby: tobias; matt: matthew; andy drew: andrew; alec alex aleck: alexander; \
        archie: archibald; gus: august augustus augustine angus; barney: barnabas bernard; bernie: bernard; chris kit: christopher christian; \
        larry laurie: laurence lawrence; len lenny: leonard; les: leslie lester; monty: montague montgomery; nat: nathaniel nathan; \
        ollie noll: oliver; pat paddy: patrick; patty patsy: patricia martha; ralphie: ralph; reg reggie: reginald; ron ronnie: ronald; \
        sid: sidney sydney; sly: sylvester; vic: victor; wally wat: walter; zeke: ezekiel; jerry gerry: jeremiah gerald jerome jeremy; geoff jeff: geoffrey jeffrey; \
        abe: abraham; al: albert alfred alan; alf alfie: alfred; arty: arthur; jake: jacob; josh: joshua; kenny ken: kenneth; donnie don: donald; \
        mitya mitka: dmitri dmitry; vanya vanka: ivan; alyosha alyoshka: alexei alexey aleksei; petya: pyotr petr; kolya: nikolai nikolay; \
        misha: mikhail; sasha shura: alexander alexandra aleksandr aleksandra; volodya: vladimir; seryozha: sergei sergey; rodya: rodion; borya: boris; \
        hansi hans: johannes johann; fritz: friedrich; sepp: josef joseph; heinz heini: heinrich; willi: wilhelm; klaus: nikolaus; \
        pepe: josé jose; paco pancho: francisco; lola: dolores; concha: concepción; nando: fernando; quique: enrique; \
        beppe peppe pino: giuseppe; gigi: luigi; nino: antonio; toni: anton antonio; \
        margot: marguerite; manon: marie; jeannot: jean; pierrot: pierre
        """.split(separator: ";").reduce(into: [:]) { table, line in
            let sides = line.split(separator: ":").map { $0.split(whereSeparator: \.isWhitespace).map(String.init) }
            for short in sides[0] { table[short, default: []].formUnion(sides[1].filter { $0 != short }) }
        }
}
