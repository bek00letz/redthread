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
            "bc": list("bc bce"),
            "century": list("century"),

            "unit": joined(oneUnit, manyUnits), "one": oneUnit, "many": manyUnits,
            "few": list("few some several many couple"),
            "half": list("half"),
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
            "that": list("that same this"),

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
            "born": list("born birth"),
            "left": list("left departed sailed embarked"),
            "arrived": list("arrived reached landed docked"),
            "history": list("war battle armistice revolution treaty coronation earthquake assassination plague epidemic "
                + "invasion election king queen emperor president"),
            "remembered": list("had once ago"),
            "reported": list("said says say told claimed insisted swore lied pretended thought believed felt guessed supposed"),
            // 1 marks a word that counts only without a capital, because "Will" is also a name.
            "condition": ["if": 0, "suppose": 0, "perhaps": 0, "planned": 0, "will": 1],
            // These go on to the end of the paragraph.
            "dream": list("dream dreams dreamed dreamt dreaming legend tale fable myth imagined remembered recalled photograph portrait"),

            // A number before a street is a house. The others say where a word and a time end.
            "street": list("street road avenue lane square drive place court way row terrace"),
            "boundary": list("and or but when while that in on at to with since until because as if so then now she he i we they "
                + "the my our your their her his by for from was is had"),
            "ending": list("s ll d ve re m"),
            "abbreviation": list("mr mrs ms dr prof st rev capt lt sgt jr sr jan feb mar apr jun jul aug sep sept oct nov dec"),
        ],
        capitalised: ["month", "weekday"],
        rules: [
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
            Rule(.bareYear, "it was|is $year END"),
            Rule(.bareYear, "START $year was|had|brought|saw|began|ended", .question),
            Rule(.date, "$years"),
            Rule(.date, "$n $bc"),
            Rule(.date, "$year $bc"),
            Rule(.century, "the $ordinal $century"),
            Rule(.numericDate, "$n / $n / $year"),
            // Times of day
            Rule(.clock, "$hour $oclock"),
            Rule(.clock, "$hour : $minute"),
            Rule(.clock, "at|by|until|before|after|around $hour in|that|this the? $part"),
            Rule(.clock, "at|by|until|before|after|around $hour END", .question),
            Rule(.date, "at|by|before|after|until|till|towards|around $part"),
            Rule(.date, "in the $part"),
            // Distances
            Rule(.later, "$rough? $n $unit $later"),
            Rule(.later, "$rough? a|an $one $later"),
            Rule(.later, "$rough? $few of? $many $later"),
            Rule(.later, "$many $later"),
            Rule(.later, "$rough? $n $unit $after STOP"),
            Rule(.later, "$rough? $n $unit $on STOP"),
            Rule(.later, "$few? $many $after STOP"),
            Rule(.later, "a|the $one $after STOP"),
            Rule(.later, "$half a|an $one $later"),
            Rule(.laterThan, "$half a|an $one $after"),
            Rule(.laterThan, "$rough? $n $unit $after"),
            Rule(.laterThan, "a|the $one $after"),
            Rule(.earlier, "$rough? $n $unit $earlier"),
            Rule(.earlier, "$rough? a|an $one $earlier"),
            Rule(.earlier, "$rough? $few of? $many $earlier"),
            Rule(.earlier, "$many $earlier"),
            Rule(.ago, "$rough? $n $unit $ago"),
            Rule(.ago, "$rough? a|an $one $ago"),
            Rule(.ago, "$half a|an $one $ago"),
            Rule(.ago, "$rough? $few of? $many $ago"),
            Rule(.ago, "$many $ago"),
            Rule(.earlier, "$rough? $n $unit $before STOP"),
            Rule(.earlier, "$rough? $n $unit $back STOP"),
            Rule(.earlier, "$few? $many $before STOP"),
            Rule(.earlier, "a|the $one $before STOP"),
            Rule(.earlier, "the $previous $one"),
            Rule(.earlier, "$half a|an $one $earlier"),
            Rule(.earlierThan, "$half a|an $one $before"),
            Rule(.earlierThan, "$rough? $n $unit $before"),
            Rule(.earlierThan, "a|the $one $before"),
            Rule(.next, "$next $part"),
            Rule(.next, "$next $one"),
            Rule(.same, "$that $part"),
            Rule(.same, "$that $season"),
            Rule(.same, "$that $one"),
            // Ages
            Rule(.age, "$who had? was|is|am|turned just|only|already|still|now? $rough? $n $yearword $old"),
            Rule(.age, "$who had? was|is|am|turned just|only|already|still|now? $rough? $n END"),
            Rule(.age, "$whos just|only|already|still|now? $rough? $n $yearword $old"),
            Rule(.age, "$whos just|only|already|still|now? $rough? $n STOP"),
            Rule(.age, "$who was|is a|an $people of $n END"),
            Rule(.age, "$who , $n STOP"),
            Rule(.age, "$who ,? $aged $n"),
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
