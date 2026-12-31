import ProjectModel
import StoryMemory
import StoryTime
import Testing

/// What the words of one sentence are taken to mean.
struct FindingTests {
    @Test func anAgeBesideANameOfUnknownKindBelongsToNobody() async throws {
        let story = try Story(["So they met Ada there. Ada was nine that winter."])
        func owner(_ kind: FoundKind) async -> [Who?] {
            let record = await MemoryReader(suggester: Namer(names: [.init("Ada", as: kind)])).read(story.project).record
            #expect(record.entities.count == 1)
            return TimeReader().read(story.project, record: record).expressions.filter { $0.meaning == .age(9...9) }.map(\.who)
        }
        let known = await owner(.known(.person)), unknown = await owner(.unknown)
        #expect(known.count == 1 && known.allSatisfy { $0 != nil })
        #expect(unknown == [nil])
    }

    static func found(_ text: String, _ names: [String] = [], language: LanguageTag = "en", _ languages: [TimeLanguage] = [.english]) async throws -> [TimeExpression] {
        // The memory doubts a name that only starts sentences.
        let story = try Story([([text] + names.map { "so \($0)" }).joined(separator: "\n\n")], language: language)
        return TimeReader(languages: languages).read(story.project, record: await story.record(names)).expressions
    }

    @Test(arguments: [
        ("They met on 3 April 1911.", "1911-04-03"),
        ("They met on the third of April, 1911.", "1911-04-03"),
        ("They met on the 3rd of April 1911, a Monday.", "1911-04-03 monday"),
        ("They met on April 3, 1911.", "1911-04-03"),
        ("They met on Mon Sept. 4 in the rain.", "*-09-04"),
        ("They met on 25/12/1911.", "1911-12-25"),
        // Either the third of October or the tenth of March.
        ("They met on 3/10/1911.", "1911"),
        ("It opened in nineteen eleven.", "1911"),
        ("It opened in nineteen hundred and four.", "1904"),
        ("It opened in the 1890s.", "1890..1899"),
        ("It opened in the fourteenth century.", "1301..1400"),
        ("It opened in 44 BC.", "44"),
        ("It opened in the winter of 1911.", "1911 winter"),
        ("In May the roses came.", "*-05"),
        ("She woke at 9:15 as usual.", "09:15"),
        ("She woke at nine in the evening.", "21:00"),
        ("Three years later the roof fell.", "+3 years"),
        ("Twenty-one days after 3 April 1911 it rained.", "+21 days"),
        ("A fortnight later it rained.", "+2 weeks"),
        ("Some weeks later it rained.", "+? weeks"),
        ("The week before, it had rained.", "-1 week"),
        ("Two or three days before, it had rained.", "-2..3 days"),
        ("A day or two later it rained.", "+1..2 days"),
        ("A year and a half later it rained.", "+15..21 months"),
        ("Two and a half years later it rained.", "+27..33 months"),
        ("A week and a half ago it rained.", "-9..12 days"),
        ("Half a year later it rained.", "+? years"),
        ("A month or so later it rained.", "+1 month"),
        ("It was 8:35 P. M. by the clock.", "20:35"),
        ("They met at 8:35 p.m. and left.", "20:35"),
        ("They met at 12:05 a.m. and left.", "00:05"),
        ("They met at 9 pm.", "21:00"),
        ("They met at 7:10 in the evening.", "19:10"),
        ("They met at eleven at night.", "23:00"),
        ("They met at two at night.", "02:00"),
        ("By 2040 nobody remembered the bridge.", "2040"),
        ("By 2040 trains stopped here.", nil),
        ("By 2040 people had forgotten.", nil),
        ("It was built then, 2035 to be exact.", "2035"),
        ("It was the thirties, he thought.", "*30s"),
        ("Back in the nineties it rained.", "*90s"),
        ("It rained in the late 90s.", "*90s"),
        ("The following year it rained.", "+1 year"),
        ("That winter it rained.", "same winter"),
    ])
    func means(_ text: String, _ meaning: String?) async throws {
        let first = try await Self.found(text).first?.meaning.description
        #expect(first == (meaning == "44" ? "-43" : meaning))
    }

    @Test(arguments: [
        ("Ada was nine that winter.", "age 9"),
        ("Ada was thirty-four years old.", "age 34"),
        ("Ada, nine, said nothing.", "age 9"),
        ("Ada turned twelve.", "age 12"),
        ("Nine-year-old Ada said nothing.", "age 9"),
        ("Ada was three-and-twenty.", "age 23"),
        ("Ada was about sixty.", "age 54..66"),
        ("Ada was nine or ten.", "age 9..10"),
        ("Ada, now forty-six, still did.", "age 46"),
        ("Ada stood up. She was in her 40s.", "age 40..49"),
        ("Ada sat down, aged nine.", "age 9"),
        ("When Ada was nine, it burned.", "at age 9"),
        ("Ada was nine when it burned.", "at age 9"),
        ("Ada had been nine the summer it burned.", "at age 9"),
        ("At the age of nine, Ada left.", "at age 9"),
        ("Ada came in. She was a woman in her forties.", "age 40..49"),
    ])
    func isAnAgeOfAda(_ text: String, _ meaning: String) async throws {
        let first = try #require(try await Self.found(text, ["Ada"]).first)
        #expect(first.meaning.description == meaning && first.who != nil)
    }

    /// Names, verbs, houses, amounts and other calendars.
    @Test(arguments: [
        "May might march, and Will may fall.", "He lived at 1911 Harbour Road.", "He lived in 1911 Harbour Road until the end.",
        "She counted 1911 bricks and 1,200 nails.", "It cost $1911.", "She was nine miles from home.", "She was one of nine.",
        "They stayed for three years.", "On the ninth of Frostmoon the giant woke.", "In the year 412 of the Long Reign it rained.",
        "He ran 3 of the 9 miles.", "They waited day after day.", "The house was nine years old.", "Spring water ran down the wall.",
        "Second, he was late.", "She read page 1850 twice.",
    ])
    func isNoTime(_ text: String) async throws {
        #expect(try await Self.found(text).filter { $0.judgement.certainty > .question } == [])
    }

    @Test func aNameIsNotAMonth() async throws {
        let text = "August Lind met May Corran in May. In August's opinion June Abbot was late."
        #expect(try await Self.found(text, ["August Lind", "August", "May Corran", "June Abbot"]).map(\.meaning.description) == ["*-05"])
    }

    @Test func anAgeBelongsToNobodyWhenTwoPeopleAreNear() async throws {
        #expect(try await Self.found("Ada met Bo. She was nine.", ["Ada", "Bo"]).map(\.who) == [nil])
        #expect(try await Self.found("Ada met Bo. She was nine.", ["Ada"]).map(\.who) == [nil], "nobody knows Bo")
        #expect(try await Self.found("Ada looked at her mother. She was forty.", ["Ada"]).map(\.who) == [nil])
        for text in ["Ada buried her father, aged seventy.", "Ada buried Karl, aged seventy.", "Bo’s father died, aged seventy."] {
            #expect(try await Self.found(text, ["Ada", "Bo"]).map(\.who) == [nil], "\(text)")
        }
    }

    @Test(arguments: [
        ("“It was in 1911,” he said.", Telling.spoken), ("He said that it was built in 1911.", .spoken), ("It was the winter of '42. It opened in 1911.", .narrated), ("— It was in 1911.", .spoken),
        ("She dreamed. It was winter. In 1911 the lock was full.", .imagined), ("If it rained in 1911, he forgot.", .imagined),
        ("It had been built in 1911.", .remembered), ("It opened in 1911.", .narrated), ("> It opened in 1911.", .letter),
    ])
    func whoSaysIt(_ text: String, _ telling: Telling) async throws {
        #expect(try await Self.found(text).last?.telling == telling)
    }

    @Test(arguments: [
        ("Ada left on 3 April 1911.", TimeExpression.Event.left), ("Ada left for Ulm on 3 April 1911.", .left), ("Ada reached Ulm on 3 April 1911.", .arrived),
        ("Ada arrived at the camp on 3 April 1911.", .arrived), ("Ada reached for it on 3 April 1911.", nil), ("Ada reached a decision on 3 April 1911.", nil),
        ("Ada left the door open on 3 April 1911.", nil), ("Ada left Bo on 3 April 1911.", nil), ("Ada landed a blow on 3 April 1911.", nil),
        ("Ada arrived at a decision on 3 April 1911.", nil), ("Ada docked his pay on 3 April 1911.", nil), ("Ada embarked on a long speech on 3 April 1911.", nil),
    ])
    func whatIsAJourney(_ text: String, _ event: TimeExpression.Event?) async throws {
        #expect(try await Self.found(text, ["Ada", "Bo"]).first?.event == event)
    }

    /// The same whether the memory knows the place, only knows that it is a name, or has never heard of it.
    @Test(arguments: [FoundKind.known(.place), .unknown, nil])
    func whatTheMemoryKnowsOfAPlaceChangesNothing(_ kind: FoundKind?) async throws {
        func read(_ text: String, _ place: String) async throws -> TimeReading {
            let story = try Story([text, "So they spoke of Ada, and of \(place)."])
            let names = [Suggestion.Name("Ada", .person)] + (kind.map { [.init(place, as: $0)] } ?? [])
            let record = await MemoryReader(suggester: Namer(names: names), finder: nil).read(story.project).record
            return TimeReader().read(story.project, record: record)
        }
        #expect(try await read("Ada left for Ulm on 3 April 1911.", "Ulm").expressions.map(\.event) == [.left])
        #expect(try await read("Ada reached Ulm on 3 April 1911.", "Ulm").expressions.map(\.event) == [.arrived])
        #expect(try await read("He lived in 1911 Harbour Road until the end.", "Harbour Road").expressions.allSatisfy { $0.judgement.certainty == .question })
        #expect(try await read("He lived at 1911 Mill Lane.", "Mill Lane").unread.map(\.otherUse) == [.house])
    }

    @Test func whoGivesBirthIsNotBorn() async throws {
        let found = try #require(try await Self.found("Ada gave birth on 3 April 1911.", ["Ada"]).first)
        #expect(found.event == .born && found.who == nil)
    }

    /// Another language is a table of words and patterns. This one is made up of a little Romanian.
    @Test func anotherLanguageIsOnlyData() async throws {
        let romanian = TimeLanguage(
            code: "ro",
            words: [
                "cardinal": ["trei": 3, "nouă": 9], "month": ["aprilie": 4, "mai": 5], "later": ["târziu": 0], "yearword": ["ani": 0],
                "many": ["ani": TimeLanguage.unit(.year)], "pronoun": ["ea": 0],
            ],
            rules: [
                .init(.date, "$day $month $year?"), .init(.bareYear, "în $year"), .init(.later, "$n $many mai $later"),
                .init(.age, "$who avea $n $yearword"),
            ]
        )
        let text = "Pe 3 aprilie 1911 a plouat. Ada avea nouă ani. Trei ani mai târziu, în 1914, a nins."
        let found = try await Self.found(text, ["Ada"], language: "ro", [.english, romanian])
        #expect(found.map(\.meaning.description) == ["1911-04-03", "age 9", "+3 years", "1914"])
        #expect(found[1].who != nil)
    }

    @Test func aLanguageWithoutRulesFindsNothingAndSaysSo() async throws {
        let story = try Story(["Pe 3 mai 1911 a plouat."], language: "ro")
        let reading = TimeReader().read(story.project)
        #expect(reading.expressions.isEmpty && reading.unknownLanguages == ["ro"])
    }

    /// "[some date in 1911]" says nothing yet, and what stands around it stays where it is.
    @Test func aHoleIsNoTime() async throws {
        #expect(try await Self.found("It burned [some day in May 1911, ask Ada].").isEmpty)
        let found = try await Self.found("It burned [on which day?] in 1911.")
        #expect(found.map(\.passage.quote) == ["1911"] && found.map(\.passage.range) == [29..<33])
        #expect(try await Self.found("It burned [on which day?] in 1911 [or 1912].").map(\.passage.quote) == ["1911"])
    }
}
