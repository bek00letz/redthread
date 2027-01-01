extension TimeLanguage {
    /// A list of words without values.
    private static func list(_ words: String) -> [String: Int] {
        Dictionary(words.split(separator: " ").map { (String($0), 0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Words in order, counted from a number.
    private static func count(from first: Int, by step: Int = 1, _ words: String) -> [String: Int] {
        Dictionary(uniqueKeysWithValues: words.split(separator: " ").enumerated().map { (String($1), first + $0 * step) })
    }

    private static func joined(_ parts: [String: Int]...) -> [String: Int] {
        parts.reduce(into: [:]) { $0.merge($1) { first, _ in first } }
    }

    private static let oneUnit = [
        "day": unit(.day), "night": unit(.day), "week": unit(.week), "fortnight": unit(.week, times: 2),
        "month": unit(.month), "year": unit(.year), "decade": unit(.year, times: 10), "century": unit(.year, times: 100),
    ]
    private static let manyUnits = [
        "days": unit(.day), "nights": unit(.day), "weeks": unit(.week), "fortnights": unit(.week, times: 2),
        "months": unit(.month), "years": unit(.year), "decades": unit(.year, times: 10), "centuries": unit(.year, times: 100),
    ]

    /// Every way to say how much, with every way to say in which direction.
    private static let distances: [Rule] = {
        let amounts = [
            "$rough? $n $unit", "$rough? $n or|to $n $unit", "$rough? $n and a $half $unit", "$rough? $n $unit and a $half",
            "$rough? $n $unit or $so", "$rough? a|an $one", "$rough? a|an $one and a $half", "$rough? a|an $one or $n",
            "$rough? a|an $one or $so", "$half a|an $one", "$rough? $few of? $many",
        ]
        let ways: [(Rule.Kind, String)] = [
            (.later, "$later"), (.earlier, "$earlier"), (.ago, "$ago"), (.later, "$after STOP"), (.later, "$on STOP"),
            (.earlier, "$before STOP"), (.earlier, "$back STOP"), (.laterThan, "$after"), (.earlierThan, "$before"),
        ]
        return amounts.flatMap { amount in ways.map { Rule($0.0, amount + " " + $0.1) } } + [
            Rule(.later, "$many $later"), Rule(.earlier, "$many $earlier"), Rule(.ago, "$many $ago"),
            Rule(.later, "$many $after STOP"), Rule(.earlier, "$many $before STOP"),
            Rule(.later, "the $one $after STOP"), Rule(.earlier, "the $one $before STOP"),
            Rule(.laterThan, "the $one $after"), Rule(.earlierThan, "the $one $before"), Rule(.earlier, "the $previous $one"),
            // "Three days after this" is counted from what was just told.
            Rule(.later, "the $one following STOP"), Rule(.later, "START $after $n $unit END"), Rule(.later, "START $after a|an $one END"),
            Rule(.later, "at the end of $n $unit END"), Rule(.later, "at the end of a|an $one END"),
            Rule(.later, "$many had? passed|elapsed|went by? STOP"),
        ] + amounts.flatMap { amount in
            // "Three weeks passed." Not "since the fire", which is another place to count from.
            [" $after this", " had? passed|elapsed|went by? STOP", " had? passed|elapsed|went by? before|and|when"].map { Rule(.later, amount + $0) }
        }
    }()

    public static let english = TimeLanguage(
        code: "en",
        words: [
            // Numbers. A tens word takes a unit after it, and `hundred` takes both.
            "cardinal": joined(
                count(from: 1, "one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen "
                    + "sixteen seventeen eighteen nineteen"),
                count(from: 20, by: 10, "twenty thirty forty fifty sixty seventy eighty ninety"),
                ["hundred": 100, "thousand": 1000]
            ),
            "ordinalWord": joined(
                count(from: 1, "first second third fourth fifth sixth seventh eighth ninth tenth eleventh twelfth thirteenth "
                    + "fourteenth fifteenth sixteenth seventeenth eighteenth nineteenth twentieth"),
                ["thirtieth": 30]
            ),
            "ordinalEnding": list("st nd rd th"),
            "numberJoin": list("and"),

            "month": joined(
                count(from: 1, "january february march april may june july august september october november december"),
                ["jan": 1, "feb": 2, "mar": 3, "apr": 4, "jun": 6, "jul": 7, "aug": 8, "sep": 9, "sept": 9, "oct": 10, "nov": 11, "dec": 12]
            ),
            "weekday": count(from: 1, "monday tuesday wednesday thursday friday saturday sunday"),
            "season": ["spring": 1, "summer": 2, "autumn": 3, "fall": 3, "winter": 4],
            "part": [
                "dawn": 1, "daybreak": 1, "sunrise": 1, "morning": 2, "noon": 3, "midday": 3, "afternoon": 4,
                "evening": 5, "dusk": 5, "sunset": 5, "night": 6, "midnight": 7,
            ],
            "oclock": list("o’clock"),
            "halfDay": ["am": 0, "pm": 12], "halfDayLetter": ["a": 0, "p": 12], "m": list("m"),
            "bc": list("bc bce"),
            "century": list("century"),

            "unit": joined(oneUnit, manyUnits), "one": oneUnit, "many": manyUnits,
            "few": list("few some several many couple"),
            "half": list("half"), "so": list("so"),
            "rough": list("about almost nearly around over than roughly barely"),
            "later": list("later afterwards afterward"),
            "earlier": list("earlier previously"),
            "ago": list("ago"),
            "after": list("after"),
            "before": list("before"),
            "on": list("on hence"),
            "back": list("back"),
            "next": list("next following"),
            "previous": list("previous preceding"),
            // 1 marks the word for the time it is now, which is not the time already spoken of.
            "that": ["that": 0, "same": 0, "this": 1],

            // Where a scene tells of these, nobody can count on that it ends on the day it began.
            "lapse": list("days nights week weeks fortnight month months year years decade decades tomorrow morrow"),
            "morrow": list("morrow"),
            // Above papers that go on from a chapter before.
            "continued": list("continued cont"),
            // Where a scene, an entry or a letter begins.
            "short": list("hour hours minute minutes moment moments second seconds while"),
            // Words that may stand in "Ulm, the morning of 3 May, later" without making a sentence of it.
            "headWord": list("the a of at in on to from by near for and or before after close early late end same later continued cont etc "
                + "day night written noon midnight ad"),
            "paper": list("letter telegram diary journal log memorandum note report cutting gazette message email notebook logbook postcard"),
            // After these, a time may be one that was planned, or somebody else's.
            "plan": list("would should could might must shall may intended meant promised expected hoped planned wanted wished arranged "
                + "agreed decided resolved determined refused ordered due going until till unless who whom whose which"),

            // Ages.
            "yearword": list("year years"),
            "old": list("old"),
            "aged": list("aged"),
            "decade": count(from: 20, by: 10, "twenties thirties forties fifties sixties seventies eighties nineties"),
            "pronoun": list("she he"),
            "narrator": list("i"),
            "whose": list("her his"),
            "is": list("s m re"),
            "being": list("was is were had been"),
            "people": list("man woman boy girl child baby lad lass widow widower"),
            "other": list("man woman boy girl child baby lad lass widow widower mother father sister brother son daughter uncle "
                + "aunt cousin grandmother grandfather nephew niece husband wife friend neighbour neighbor stranger doctor "
                + "captain priest teacher sergeant officer"),

            // What a sentence is about.
            // 1 marks a word that doesn't say who is born.
            "born": ["born": 0, "birth": 1],
            // 1 marks a verb that is about nothing but travelling.
            "left": ["left": 0, "embarked": 0, "departed": 1, "sailed": 1],
            "arrived": ["reached": 0, "landed": 0, "docked": 0, "arrived": 1],
            "toPlace": list("at in from to for"),
            // "Arrived at a decision" is no journey.
            "anyOne": list("a an it"),
            // What may stand between leaving or arriving and the date, beside the name of a place.
            "onTheWay": list("at in from to for the on home there here back again alone safely together"),
            "history": list("war battle armistice revolution treaty coronation earthquake assassination plague epidemic "
                + "invasion election king queen emperor president"),
            "remembered": list("had once ago"),
            "reported": list("said says say told claimed insisted swore lied pretended thought believed felt guessed supposed"),
            // 1 marks a word that counts only without a capital, because "Will" is also a name.
            "condition": ["if": 0, "suppose": 0, "perhaps": 0, "planned": 0, "will": 1],
            // These go on to the end of the paragraph, unless nobody does them: "By 2040 nobody remembered the bridge."
            "nobody": list("nobody none no not never hardly"),
            "dream": list("dream dreams dreamed dreamt dreaming legend tale fable myth imagined remembered recalled photograph portrait"),

            // What a number is when it is no year. For a label, 1 marks a shortened word with a full stop.
            "street": list("street road avenue lane square drive place court way row terrace"),
            "currency": list("dollar dollars pound pounds franc francs euro euros mark marks crown crowns shilling shillings guinea guineas "
                + "penny pence cent cents rouble roubles ruble rubles lira yen florins ducats"),
            "paid": list("paid pay pays paying cost costs owed owes earned worth"),
            "measure": list("metre metres meter meters kilometre kilometres kilometer kilometers mile miles foot feet yard yards inch inches "
                + "acre acres hectares ton tons tonnes kilo kilos kilograms grams litres liters gallons degrees watts volts percent hours minutes seconds"),
            "counted": list("people persons men women children boys girls souls soldiers sailors troops workers passengers prisoners refugees "
                + "inhabitants villagers families guests others horses sheep cattle ships houses trees books pages words copies votes seats times bricks"),
            "pluralEnding": list("s"),
            "notPlural": list("was is has his its this thus less unless perhaps always sometimes across besides towards nowadays"),
            "label": ["no": 1, "nr": 1].merging(list("number room flight page chapter line channel bus route highway unit apartment flat gate "
                + "platform track locker cell box extension code channel frequency article section paragraph verse psalm lot serial")) { one, _ in one },
            // Before a number, these say that it may be a year whatever comes after.
            "whenWord": list("in since until till during throughout by before after from circa early late mid year"),
            "article": list("the"),
            "alsoAVerb": list("may march mar"),
            // Where a word and a time end.
            "boundary": list("and or but when while that in on at to with since until because as if so then now she he i we they "
                + "the my our your their her his by for from was is had"),
            "abbreviation": list("a p mr mrs ms dr prof st rev capt lt sgt jr sr jan feb mar apr jun jul aug sep sept oct nov dec"),
        ],
        capitalised: ["month", "weekday"],
        rules: distances + [
            // Dates
            Rule(.date, "$weekday? ,? the? $day of? $month ,? $year? ,? a? $weekday?"),
            Rule(.date, "$weekday? ,? $month $day ,? $year ,? a? $weekday?"),
            Rule(.date, "$weekday? ,? $month $day END"),
            Rule(.date, "$month of? ,? $year"),
            Rule(.date, "$season of? ,? $year"),
            Rule(.date, "in|since|until|till|during|throughout|early|late|mid|last|next $month"),
            Rule(.date, "by|from|to|of|through|before|after|around $month", .question),
            Rule(.date, "$weekday $part?"),
            Rule(.date, "in|during|throughout|since|until|by the? $season", .question),
            Rule(.bareYear, "in|since|until|till|during|throughout|early|late|mid|year|between|circa $year"),
            Rule(.bareYear, "from|to|before|after|by $year END"),
            Rule(.bareYear, "of|about|around|and|or $year END", .question),
            // "By 2040 nobody remembered the bridge."
            Rule(.bareYear, "START from|before|after|by $year UNCOUNTED"),
            Rule(.bareYear, "it|year was|is $year END"),
            Rule(.bareYear, "$year ,? to be exact|precise"),
            Rule(.bareYear, "START $year was|had|brought|saw|began|ended", .question),
            Rule(.date, "$years"),
            // Whose thirties or how many degrees is for the author to say.
            Rule(.date, "it was the early|late|mid? $decade"),
            Rule(.date, "back in the early|late|mid? $decade"),
            Rule(.date, "in|during|since|until|of|by the early|late|mid? $decade", .question),
            Rule(.date, "$n $bc"),
            Rule(.date, "$year $bc"),
            Rule(.century, "the $ordinal $century"),
            Rule(.numericDate, "$n / $n / $year"),
            // Times of day
            Rule(.clock, "$hour $oclock"),
            Rule(.clock, "$hour : $minute"),
            Rule(.clock, "$hour : $minute $halfDay"),
            Rule(.clock, "$hour : $minute $halfDayLetter $m"),
            Rule(.clock, "$hour $halfDay"),
            Rule(.clock, "$hour $halfDayLetter $m"),
            Rule(.clock, "$hour : $minute in|that|this|at the? $part"),
            Rule(.clock, "at|by|until|before|after|around $hour in|that|this|at the? $part"),
            Rule(.clock, "at|by|until|before|after|around $hour END", .question),
            Rule(.date, "at|by|before|after|until|till|towards|around $part"),
            Rule(.date, "in the $part"),
            // Distances
            Rule(.next, "$next $part"),
            Rule(.next, "$next $one"),
            Rule(.next, "the $part $after STOP"), Rule(.next, "the $part following STOP"), Rule(.next, "on|upon the $morrow"),
            Rule(.next, "$next $weekday"),
            Rule(.soon, "not very? long $after STOP"), Rule(.soon, "not very? long $after this|that"), Rule(.soon, "not very? long $later"),
            Rule(.soon, "soon|shortly $after STOP"), Rule(.soon, "soon|shortly $after this|that"), Rule(.soon, "soon|shortly $later"),
            Rule(.soon, "START $after this|that END"),
            Rule(.soon, "$rough? $n $short $later"), Rule(.soon, "a|an few? $short $later"), Rule(.soon, "half an $short $later"),
            Rule(.soon, "some|several $short $later"), Rule(.soon, "START $short $later"), Rule(.soon, "a|an $short or $n $later"),
            Rule(.soon, "some time $later"), Rule(.soon, "a little $later"),
            Rule(.same, "$that $part"),
            Rule(.same, "$that $season"),
            Rule(.same, "$that $one"),
            // Ages
            Rule(.age, "$who had? was|is|am|turned just|only|already|still|now? $rough? $n $yearword $old"),
            Rule(.age, "$who had? was|is|am|turned just|only|already|still|now? $rough? $n END"),
            Rule(.age, "$whos just|only|already|still|now? $rough? $n $yearword $old"),
            Rule(.age, "$whos just|only|already|still|now? $rough? $n STOP"),
            Rule(.age, "$who was|is a|an $people of $n END"),
            Rule(.age, "$who had? was|is|am|turned just|only|already|still|now? $rough? $n or $n $yearword? $old? END"),
            Rule(.age, "$who , just|only|already|still|now|barely? $rough? $n STOP"),
            Rule(.age, "$who ,? $aged $n"),
            Rule(.age, "$aged $n STOP"),
            Rule(.age, "$n $yearword $old $who"),
            Rule(.age, ", $n $yearword $old", .question),
            Rule(.age, "in $whose early|late|mid|middle? $decade"),
            Rule(.atAge, "when|once $who was|turned just|only|already|still|barely? $n $yearword $old"),
            Rule(.atAge, "when|once $who was|turned just|only|already|still|barely? $n END"),
            // "She was nine when her father left" is about then, not about now.
            Rule(.atAge, "$who had? been|was|turned just|only|already|still|barely? $n $yearword? $old? when"),
            Rule(.atAge, "$who had? been|was|turned just|only|already|still|barely? $n $yearword? $old? the year|month|week|day|night|spring|summer|autumn|winter"),
            Rule(.atAge, "$who had been $n $yearword? $old? END"),
            Rule(.atAge, "until|till|before|since|after $who was|turned $n $yearword? $old? END", .question),
            Rule(.atAge, "age of $n"),
            Rule(.atAgeOrClock, "at $n , $who"),
        ]
    )
}
