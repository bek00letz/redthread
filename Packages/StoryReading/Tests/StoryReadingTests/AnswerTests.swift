import Foundation
import PracticeBook
import ProjectModel
import ProjectSession
import StoryCards
import StoryFacts
import StoryMemory
import StoryTime
import Testing
@testable import StoryReading

/// Says exactly what a test tells it about each paragraph.
struct Told: NameSuggester {
    var names: [Suggestion.Name]
    var inside: [Suggestion.Inside] = []
    var notNames: [String] = []
    let fingerprint = "told"
    func suggest(_ request: SuggestionRequest) async throws -> Suggestion {
        Suggestion(
            names: names.filter { request.passage.contains($0.written) }, inside: inside.filter { request.passage.contains($0.quote) },
            notNames: notNames.filter { request.passage.contains($0) }
        )
    }
}

@MainActor @Suite(.serialized)
struct AnswerTests {
    let desk: Desk
    init() throws { desk = try Desk() }

    /// A project with one paragraph for each text, each in a chapter of its own.
    private func open(_ chapters: [String], _ names: [Suggestion.Name], inside: [Suggestion.Inside] = [], notNames: [String] = []) async throws -> BookReader {
        var ids = IdentityMaker(Dice(3)), project = Project(id: ids.make(), title: "Trial")
        for text in chapters {
            let id = try project.addSection(role: .chapter, ids: &ids)
            try project.type(text, replacing: 0..<0, in: id, ids: &ids)
        }
        let model = ReadingModel(names: Told(names: names, inside: inside, notNames: notNames), phrases: PracticeSorter(PracticeSuggester()))
        let reader = BookReader(try desk.open(project), model: model, conditions: Weather(), pace: .hurried)
        try await wait { reader.isAtRest }
        return reader
    }

    private func chapter(_ number: Int, of reader: BookReader) -> SectionID { reader.session.project.outline.all[number] }

    /// Answers, sees that the question goes at once and stays away after the next reading, takes it back and answers again.
    private func settle(_ reader: BookReader, _ reply: Reply, _ isMeant: (BookQuestion) -> Bool) async throws -> BookReading {
        let asked = reader.questions.first(where: isMeant)
        let question = try #require(asked, "\(reader.questions.map(\.id))")
        let before = reader.session.project
        try reader.answer(question, reply)
        #expect(!reader.questions.contains { $0.id == question.id })
        try await wait { reader.isAtRest }
        #expect(!reader.questions.contains { $0.id == question.id })
        let after = reader.reading!
        #expect(reader.session.undoName == "Answer")
        reader.session.undo()
        #expect(reader.session.project == before)
        try await wait { reader.isAtRest }
        #expect(reader.questions.contains { $0.id == question.id })
        reader.session.redo()
        try await wait { reader.isAtRest }
        #expect(!reader.questions.contains { $0.id == question.id })
        return after
    }

    private func isWhose(_ question: BookQuestion) -> Bool { if case .whose = question.subject { true } else { false } }

    private func isWho(_ question: BookQuestion, _ isMeant: (MemoryQuestion.Subject) -> Bool) -> Bool {
        if case .who(let asked) = question.subject { isMeant(asked.subject) } else { false }
    }

    @Test func twoNamesAreOneOrTwo() async throws {
        for reply in [Reply.yes, .no] {
            let reader = try await open(
                ["Elizabeth Ardle poured the tea. Later we heard Bess sing."], [.init("Elizabeth Ardle", .person), .init("Bess", .person, sameAs: "Elizabeth Ardle")]
            )
            let reading = try await settle(reader, reply) { isWho($0) { if case .same = $0 { true } else { false } } }
            #expect(reading.record.entities.filter { $0.kind == .known(.person) }.count == (reply == .yes ? 1 : 2))
            await reader.close()
        }
    }

    @Test func somebodyWithoutANameIsKnownHereOnly() async throws {
        let text = "Pim waited for her father. August Fenn came late."
        let reader = try await open([text, "Pim saw her father again."], [
            .init("Pim", .person), .init("August Fenn", .person), .init("her father", .person, form: .implied, sameAs: "August Fenn"),
        ])
        let question = try #require(reader.questions.first { isWho($0) { if case .same = $0 { true } else { false } } })
        #expect(question.replies == [.yes, .no, .notThisOne])
        let not = try await settle(reader, .no) { $0.id == question.id }
        #expect(not.record.entities.first { $0.label == "August Fenn" }?.mentions.contains { $0.passage.quote == "her father" } == false)
        reader.session.undo()
        try await wait { reader.isAtRest }
        let reading = try await settle(reader, .yes) { $0.id == question.id }
        let august = try #require(reading.record.entities.first { $0.label == "August Fenn" })
        #expect(august.mentions.contains { $0.passage.quote == "her father" && $0.judgement == .author && $0.section == chapter(0, of: reader) })
        #expect(!august.mentions.contains { $0.passage.quote == "her father" && $0.section == chapter(1, of: reader) })
        await reader.close()
    }

    @Test func aNameIsAPersonAPlaceOrNothing() async throws {
        for reply in [Reply.kind(.person), .kind(.place), .notAName] {
            let reader = try await open(["They spoke of Ostrey. Then Ostrey was gone."], [.init("Ostrey", .person), .init("Ostrey", .place)])
            let reading = try await settle(reader, reply) { isWho($0) { if case .kind = $0 { true } else { false } } }
            switch reply {
            case .kind(let kind): #expect(reading.record.entities.first?.kind == .known(kind))
            default: #expect(reading.record.entities.isEmpty)
            }
            await reader.close()
        }
    }

    /// Plain rules say person. A model says place, or that it is no name. The author has the last word, also with "not this one".
    @Test func whereRulesAndModelDisagreeTheAuthorIsAskedOnce() async throws {
        for (names, notNames) in [([Suggestion.Name("Mara", .place)], []), ([], ["Mara"])] {
            for reply in [Reply.kind(.person), .kind(.place), .notAName, .notThisOne] {
                let reader = try await open(["“No,” said Mara. They all liked Mara."], names, notNames: notNames)
                let reading = try await settle(reader, reply) { isWho($0) { if case .kind = $0 { true } else { false } } }
                let mara = reading.record.entities.first { $0.label == "Mara" }
                switch reply {
                case .kind(let kind): #expect(mara?.kind == .known(kind) && mara?.kindJudgement == .author)
                case .notAName: #expect(mara == nil)
                default: #expect(mara != nil)
                }
                #expect(reader.questions.isEmpty)
                await reader.close()
            }
        }
    }

    /// The text puts one place in two others.
    @Test func aPlaceIsInsideAnotherOrNot() async throws {
        for reply in [Reply.yes, .no] {
            let reader = try await open(
                ["Holm lay in Vik. Holm lay in Ness."], [.init("Holm", .place), .init("Vik", .place), .init("Ness", .place)]
            )
            func asksAboutVik(_ question: BookQuestion) -> Bool {
                isWho(question) { if case .inside(_, let outer) = $0 { reader.reading?.entity(outer)?.label == "Vik" } else { false } }
            }
            let reading = try await settle(reader, reply, asksAboutVik)
            let vik = reading.record.containments.filter { reading.entity($0.outer)?.label == "Vik" }
            #expect(vik.map(\.judgement) == (reply == .yes ? [.author] : []))
            await reader.close()
        }
    }

    @Test func wordsAboutNobodyAndFactsThatBothHold() async throws {
        let reader = try await open(
            ["Everyone liked Ilse. Ilse had green eyes. Tom looked at Mara. Her hair was red.", "Ilse had brown eyes."],
            [.init("Ilse", .person), .init("Tom", .person), .init("Mara", .person)]
        )
        _ = try await settle(reader, .saysNothing, isWhose)
        let reading = try await settle(reader, .bothRight) { if case .twoFacts = $0.subject { true } else { false } }
        #expect(reading.facts.pairs.isEmpty && reading.facts.facts.count >= 2)
        await reader.close()
    }

    @Test func datesThatDoNotMatch() async throws {
        for isRight in [true, false] {
            let reader = try await open(["It was Tuesday, 3 May 1926. The post was late."], [])
            let words = try #require(reader.questions.first?.passages.first)
            let reading = try await settle(reader, isRight ? .bothRight : .notADate(words)) { if case .dates = $0.subject { true } else { false } }
            #expect(reading.timeline.mismatches.isEmpty && (reading.timeline.moment(at: words) != nil) == isRight)
            await reader.close()
        }
    }

    @Test func wordsAreAboutThisOneOrNotAboutThem() async throws {
        let text = "Tom looked at Mara. Her hair was red.", names = [Suggestion.Name("Tom", .person), .init("Mara", .person)]
        let reader = try await open([text], names), question = try #require(reader.questions.first(where: isWhose))
        func id(_ name: String) throws -> ItemID { try #require(reader.reading?.record.entities.first { $0.label == name }).id }
        let mara = try id("Mara"), tom = try id("Tom")
        #expect(Set(question.about) == [mara, tom])
        let reading = try await settle(reader, .one(mara), isWhose)
        let hair = try #require(reading.facts(about: mara).first { $0.words.quote.string.contains("red") })
        #expect(hair.judgement == .author)
        // The other way round: not his, so it can only be hers, and that is still a question.
        reader.session.undo()
        try await wait { reader.isAtRest }
        try reader.answer(try #require(reader.questions.first(where: isWhose)), .notOne(tom))
        try await wait { reader.isAtRest }
        let left = try #require(reader.questions.first(where: isWhose))
        #expect(left.about == [mara] && !left.replies.contains(.one(tom)))
        try reader.answer(left, .notOne(mara))
        try await wait { reader.isAtRest }
        #expect(!reader.questions.contains(where: isWhose))
        await reader.close()
    }

    /// The right one may be somebody the question never thought of.
    @Test func wordsCanBeAboutSomebodyElse() async throws {
        let text = "Tom looked up. The sailor turned round. His hair was red. “My name is Jorrit,” he said. They sat in Vell."
        let names = [Suggestion.Name("Tom", .person), .init("Jorrit", .person), .init("Vell", .place)]
        let reader = try await open([text], names), question = try #require(reader.questions.first(where: isWhose)), reading = try #require(reader.reading)
        func id(_ name: String) throws -> ItemID { try #require(reading.record.entities.first { $0.label == name }).id }
        let tom = try id("Tom"), jorrit = try id("Jorrit"), vell = try id("Vell")
        let shown = try #require(StoryCard(tom, in: reading, questions: [question], follow: reader.place) { _ in "One" }?.question)
        let others = try #require(CardChoices(besides: shown, reading, reader.session.project, follow: reader.place))
        #expect(others.all.map(\.id) == [jorrit] && others.title == "No, Jorrit")
        #expect(!question.canMean(vell, in: reading), "A place has no hair")
        #expect(throws: AnswerProblem.self) { try reader.answer(question, .one(vell)) }
        let after = try await settle(reader, .one(jorrit), isWhose)
        #expect(after.facts(about: jorrit).contains { $0.judgement == .author } && after.facts(about: tom).isEmpty)
        #expect(!reader.questions.contains(where: isWhose))
        await reader.close()
    }

    @Test func aDistanceIsCountedFromSomewhere() async throws {
        let chapters = ["It was 3 May 1911. The post was late.", "Three years later the post was early."]
        for isFrom in [true, false] {
            let reader = try await open(chapters, [])
            func isMeant(_ question: BookQuestion) -> Bool { if case .countedFrom = question.subject { true } else { false } }
            let question = try #require(reader.questions.first(where: isMeant), "\(reader.questions.map(\.id))")
            let reply = try #require(question.replies.first { reply in
                switch reply {
                case .from(let words): isFrom && words.quote.string.contains("1911")
                case .notADate: !isFrom
                default: false
                }
            })
            let reading = try await settle(reader, reply, isMeant)
            let later = reading.timeline.moment(at: question.passages[0])
            #expect(later?.placement.description.hasPrefix("1914") == (isFrom ? true : nil))
            await reader.close()
        }
    }

    // MARK: Not now, and never

    /// Nothing puts a question off any more, but a book from before may say that one was.
    @Test func whatWasOncePutOffComesBackOnItsDay() async throws {
        let reader = try await open(["Tom looked at Mara. Her hair was red."], [.init("Tom", .person), .init("Mara", .person)])
        // Just before midnight in one place, and already the next day in another.
        let now = try Date("2031-03-30T22:30:00Z", strategy: .iso8601), berlin = TimeZone(identifier: "Europe/Berlin")!
        func set(_ days: Double, _ zone: TimeZone) {
            reader.session.clock = WritingClock(now: { now.addingTimeInterval(days * 86_400) }, timeZone: { zone })
        }
        set(0, berlin)
        let words = try #require(reader.questions.first(where: isWhose)?.passages.first)
        try reader.session.change("Answer") { project, ids in
            project.addDecision(.later, passages: [words], answer: Decision.Kind.fact.name, comesBack: CalendarDay("2031-04-07")!, ids: &ids)
            return nil
        }
        try await wait { reader.isAtRest }
        #expect(!reader.questions.contains(where: isWhose) && reader.reading!.lostAnswers.isEmpty)
        set(0, TimeZone(identifier: "Pacific/Honolulu")!)
        #expect(!reader.questions.contains(where: isWhose))
        set(6, berlin)
        #expect(!reader.questions.contains(where: isWhose))
        set(7, berlin)
        // An answer takes its place.
        try reader.answer(try #require(reader.questions.first(where: isWhose)), .saysNothing)
        #expect(reader.session.project.decisions.map(\.kind) == [.misread])
        await reader.close()
    }

    /// Every sort of question can be refused for good, and another Mac doesn't ask it either.
    @Test func neverMeansNever() async throws {
        let books: [([String], [Suggestion.Name], [Suggestion.Inside])] = [
            (["Elizabeth Ardle poured the tea. Later we heard Bess sing."], [.init("Elizabeth Ardle", .person), .init("Bess", .person, sameAs: "Elizabeth Ardle")], []),
            (["Pim waited for her father. August Fenn came late."], [
                .init("Pim", .person), .init("August Fenn", .person), .init("her father", .person, form: .implied, sameAs: "August Fenn"),
            ], []),
            (["They spoke of Ostrey. Then Ostrey was gone."], [.init("Ostrey", .person), .init("Ostrey", .place)], []),
            (["Holm lay in Vik. Holm lay in Ness."], [.init("Holm", .place), .init("Vik", .place), .init("Ness", .place)], []),
            (["Tom looked at Mara. Her hair was red."], [.init("Tom", .person), .init("Mara", .person)], []),
            (["Ilse had green eyes.", "Ilse had brown eyes."], [.init("Ilse", .person)], []),
            (["It was Tuesday, 3 May 1926. The post was late."], [], []),
            (["It was 3 May 1911.", "Three years later the post was early."], [], []),
        ]
        for (chapters, names, inside) in books {
            let reader = try await open(chapters, names, inside: inside)
            #expect(!reader.questions.isEmpty, "\(chapters)")
            for question in reader.questions {
                #expect(question.replies.last == .notThisOne)
                _ = try await settle(reader, .notThisOne) { $0.id == question.id }
            }
            #expect(reader.questions.isEmpty && reader.reading!.lostAnswers.isEmpty, "\(chapters)")
            let project = reader.session.project
            await reader.close()
            let elsewhere = try Desk(), model = ReadingModel(names: Told(names: names, inside: inside), phrases: PracticeSorter(PracticeSuggester()))
            let other = BookReader(try elsewhere.open(project), model: model, conditions: Weather(), pace: .hurried)
            try await wait { other.isAtRest }
            #expect(other.questions.isEmpty, "\(chapters)")
            await other.close()
        }
    }

    private enum Edit: CaseIterable { case little, much, retyped, sentence, moved, split, before, inserted, other }

    /// A no holds for what the words become as well. "Don't ask this" holds only as long as they stay.
    @Test(arguments: [Reply.notThisOne, .saysNothing])
    func whatWasRefusedStaysAwayWhileItIsBeingEdited(_ reply: Reply) async throws {
        let names = [Suggestion.Name("Tom", .person), .init("Mara", .person)], text = "Tom looked at Mara. Her hair was red. The post was late."
        for edit in Edit.allCases {
            let reader = try await open([text, "Nothing happened here."], names), session = reader.session, id = chapter(0, of: reader)
            let question = try #require(reader.questions.first(where: isWhose))
            try reader.answer(question, reply)
            func place(_ words: String) -> Range<Int> { session.project.sections[id]!.plainText.onlyPlace(of: words)! }
            switch edit {
            case .little: try session.type("dark red", replacing: place("red"), in: id)
            case .much:
                for (old, new) in [("hair was", "eyes were"), ("red", "green")] { try session.type(new, replacing: place(old), in: id) }
            case .retyped: try session.type("Her hair was brown", replacing: place("Her hair was red"), in: id)
            case .sentence:
                // Taken out altogether, and something else written there. That is new.
                try session.type("", replacing: place("Her hair was red. "), in: id)
                try session.type(" He had seen nobody. Her coat smelled of smoke.", replacing: place(" The post was late."), in: id)
            case .moved:
                try session.change("Move") { project, ids in
                    let words = try project.cut(place("Her hair was red. "), in: id, ids: &ids), end = project.sections[id]!.length - 1
                    try project.paste(words, replacing: end..<end, in: id, ids: &ids)
                    return nil
                }
            case .split: try session.change("Return") { project, ids in try project.splitBlock(at: place(" was red").lowerBound, in: id, ids: &ids); return nil }
            case .before: try session.type("Once more, ", replacing: 0..<0, in: id)
            case .inserted: try session.change("Return") { project, ids in try project.splitBlock(at: place("Her").lowerBound, in: id, ids: &ids); return nil }
            case .other: try session.type(" Tom looked at Mara. Her eyes were green.", replacing: place("The post was late.").upperBound..<place("The post was late.").upperBound, in: id)
            }
            try await wait { reader.isAtRest }
            let words = reader.questions.filter(isWhose).map { $0.passages[0].quote.string }
            switch edit {
            // Another one may be asked.
            case .other: #expect(words.count == 1 && words[0].contains("green"), "\(edit)")
            case .sentence: #expect(words.allSatisfy { !$0.contains("hair") }, "\(edit)")
            case .little, .much, .retyped: #expect(words.isEmpty == (reply != .notThisOne), "\(edit): \(words)")
            default: #expect(words.isEmpty, "\(edit): \(words)")
            }
            #expect(reader.reading!.lostAnswers.isEmpty, "\(edit)")
            await reader.close()
        }
    }

    /// The table in docs/READING.md, one row after the other, whatever the reading makes of the words.
    @Test func whenAQuestionIsTheOneThatWasSettled() throws {
        let text = "Tom sat. Her hair was red as a fox. Nobody spoke."
        func isAsked(_ words: String, in paragraph: Int = 0, _ edit: (inout Project, SectionID, inout IdentityMaker) throws -> Void) throws -> Bool {
            var ids = IdentityMaker(Dice(7)), project = Project(id: ids.make())
            let id = try project.addSection(role: .chapter, ids: &ids)
            try project.type(text + "\nThe end.", replacing: 0..<0, in: id, ids: &ids)
            func passage(_ words: String, _ paragraph: Int) throws -> Passage {
                let block = project.sections[id]!.blocks[paragraph]
                return project.passage(in: block.id, try #require(block.plainText.onlyPlace(of: words), "\(block.plainText)"))!
            }
            project.addDecision(.stillFits, passages: [try passage("hair was red as a fox", 0)], ids: &ids)
            try edit(&project, id, &ids)
            let asked = try passage(words, paragraph)
            let question = BookQuestion(id: "", subject: .dates(Mismatch(reason: .age, passages: [asked])), about: [], passages: [asked], replies: [])
            return !SettledQuestions(project, StoryRecord()).left(of: [question]).isEmpty
        }
        func place(_ words: String, _ project: Project, _ id: SectionID) -> Range<Int> { project.sections[id]!.plainText.onlyPlace(of: words)! }
        #expect(try !isAsked("hair was red") { _, _, _ in })
        #expect(try isAsked("Nobody spoke") { _, _, _ in })
        #expect(try isAsked("Tom sat") { _, _, _ in })
        // A lot, until only the first letter is left.
        #expect(try !isAsked("his coat hung there") { try $0.type("is coat hung there", replacing: place("air was red as a fox", $0, $1), in: $1, ids: &$2) })
        // Something else in the same place, and nearly the same with the sentence around it.
        #expect(try !isAsked("coat smelled") { try $0.type("coat smelled", replacing: place("hair was red as a fox", $0, $1), in: $1, ids: &$2) })
        #expect(try !isAsked("hair was dark as a fox") { try $0.type("All her hair was dark as a fox", replacing: place("Her hair was red as a fox", $0, $1), in: $1, ids: &$2) })
        #expect(try isAsked("coat smelled") { try $0.type("All her coat smelled", replacing: place("Her hair was red as a fox", $0, $1), in: $1, ids: &$2) })
        // Either half after a split, and joined again.
        for words in ["hair was", "red as a fox"] {
            #expect(try !isAsked(words, in: words == "hair was" ? 0 : 1) { try $0.splitBlock(at: place(" red as", $0, $1).lowerBound, in: $1, ids: &$2) })
        }
        #expect(try isAsked("Nobody spoke", in: 1) { try $0.splitBlock(at: place(" red as", $0, $1).lowerBound, in: $1, ids: &$2) })
        #expect(try !isAsked("hair was red as a fox") { project, id, ids in
            try project.splitBlock(at: place(" red as", project, id).lowerBound, in: id, ids: &ids)
            try project.type("", replacing: place("\n red", project, id).lowerBound..<place("\n red", project, id).lowerBound + 1, in: id, ids: &ids)
        })
        // Moved, and copied.
        #expect(try !isAsked("hair was red", in: 1) { project, id, ids in
            let words = try project.cut(place("Her hair was red as a fox. ", project, id), in: id, ids: &ids), end = project.sections[id]!.length - 2
            try project.paste(words, replacing: end..<end, in: id, ids: &ids)
        })
        #expect(try isAsked("hair was red", in: 1) { project, id, ids in
            let words = try project.copy(place("Her hair was red as a fox. ", project, id), in: id), end = project.sections[id]!.length - 2
            try project.paste(words, replacing: end..<end, in: id, ids: &ids)
        })
    }

    /// Answers about people go by what they are called, also under another name or in a new identity.
    @Test func answersFollowAPersonWhoIsRenamed() async throws {
        let text = "Pim waited for her father. August Fenn came late. August Fenn had gone by noon."
        func names(_ name: String) -> [Suggestion.Name] {
            [.init("Pim", .person), .init(name, .person), .init("her father", .person, form: .implied, sameAs: name)]
        }
        for reply in [Reply.yes, .no, .notThisOne] {
            let reader = try await open([text], names("August Fenn")), session = reader.session
            let asked = reader.questions.first { isWho($0) { if case .same = $0 { true } else { false } } }
            try reader.answer(try #require(asked), reply)
            try session.change("Rename") { project, _ in
                let changes = project.texts.compactMap { text -> Project.NameChange? in
                    let parts = text.text.string.ranges(of: "August Fenn").map { range in
                        Project.NameChange.Part(range.lowerBound.utf16Offset(in: text.text.string)..<range.upperBound.utf16Offset(in: text.text.string), "Otto Lark")
                    }
                    return parts.isEmpty ? nil : .init(text.place, was: text.text, parts: parts)
                }
                try project.rename(changes)
                return nil
            }
            let project = session.project
            await reader.close()
            // A Mac that never knew the old name.
            let elsewhere = try Desk(), model = ReadingModel(names: Told(names: names("Otto Lark")), phrases: PracticeSorter(PracticeSuggester()))
            let other = BookReader(try elsewhere.open(project), model: model, conditions: Weather(), pace: .hurried)
            try await wait { other.isAtRest }
            #expect(!other.questions.contains { isWho($0) { if case .same = $0 { true } else { false } } }, "\(reply)")
            let otto = try #require(other.reading!.record.entities.first { $0.label == "Otto Lark" })
            #expect(otto.mentions.contains { $0.passage.quote == "her father" } == (reply == .yes), "\(reply)")
            await other.close()
        }
    }

    // MARK: Said without being asked

    @Test func whatTheAuthorSaysAboutTime() async throws {
        let reader = try await open(["It was 3 May 1911. Mara was late. In 1920 the bridge fell."], [.init("Mara", .person)]), session = reader.session
        let world = session.project.worlds[0].id, block = session.project.sections[chapter(0, of: reader)]!.blocks[0]
        let mara = try #require(reader.reading?.order.first)
        func words(_ text: String) -> Passage { session.project.passage(in: block.id, block.plainText.onlyPlace(of: text)!)! }
        func settled(_ answer: TimeAnswer) async throws -> Timeline {
            try reader.keep(answer)
            try await wait { reader.isAtRest }
            #expect(reader.reading!.lostAnswers.isEmpty && session.undoName == "Answer")
            return reader.reading!.timeline
        }
        var timeline = try await settled(.anchor(words("1920")))
        #expect(timeline.anchors[world] == timeline.moment(at: words("1920"))?.id)
        timeline = try await settled(.realHistory(words("1920")))
        #expect(timeline.moment(at: words("1920"))?.movement == .fixed && timeline.anchors[world] == timeline.moment(at: words("1911"))?.id)
        timeline = try await settled(.notADate(words("1920")))
        #expect(timeline.moment(at: words("1920")) == nil)
        timeline = try await settled(.sameTime(words("Mara was late"), words("3 May 1911")))
        #expect(timeline.moment(at: words("Mara was late"))?.placement.description.hasPrefix("1911-05-03") == true)
        #expect(session.project.decisions.map(\.kind) == [.notADate, .sameTime])

        // A birth moves with the story, in one undo with the date it hangs on, unless it really happened.
        for isReal in [false, true] {
            timeline = try await settled(.born(mara, StoryDate(1880, 5), isReal: isReal, in: world))
            let before = session.project, reading = reader.reading!
            let result = try #require(timeline.consequences(of: .anchor(in: world, to: StoryDate(1924))))
            try session.change("Move story") { project, ids in
                try project.type("1924", replacing: words("1911").range, in: chapter(0, of: reader), ids: &ids)
                project.moveBirths(with: result, in: reading)
                return nil
            }
            let births = session.project.decisions.filter { $0.kind == .born }
            #expect(births.map(\.answer) == [isReal ? "1880-05" : "1893-05"])
            session.undo()
            #expect(session.project == before)
            try await wait { reader.isAtRest }
        }
        #expect(throws: AnswerProblem.notAnAnswer) { try reader.keep(.born(mara, StoryDate(years: 1890...1899), isReal: false, in: world)) }
        await reader.close()
    }

    @Test func aFactTheAuthorPointsAt() async throws {
        let reader = try await open(["Mara sang. The tide turned."], [.init("Mara", .person)]), project = reader.session.project
        let block = project.sections[chapter(0, of: reader)]!.blocks[0], mara = try #require(reader.reading?.order.first)
        let words = project.passage(in: block.id, block.plainText.onlyPlace(of: "The tide turned")!)!
        try reader.keep(.fact(words, of: mara, .habits))
        try await wait { reader.isAtRest }
        #expect(reader.reading!.facts(about: mara).contains { $0.words == words && $0.kind == .habits && $0.judgement == .author })
        try reader.keep(.notAbout(words, mara))
        #expect(reader.session.project.decisions.map(\.kind) == [.notAbout])
        await reader.close()
    }

    @Test func namesTheBookKnowsAreNoMistakes() async throws {
        let text = "Everyone liked Ilse Brandtov. Ilse Brandtov slept. Everyone liked Tobbin. Everyone liked Tobin. Tobin slept. Then Grelk laughed. Grelk sat down."
        let names = ["Ilse Brandtov", "Tobbin", "Tobin", "Grelk"].map { Suggestion.Name($0, .person) }
        let reader = try await open([text], names), world = reader.session.project.worlds[0].id
        let known = reader.reading!.spellings
        #expect(known.isSuperset(of: ["Ilse", "Brandtov", "Tobin", "Grelk"]))
        // Written once and nearly like another name, it may be a slip.
        #expect(known.isDisjoint(with: ["Tobbin", "ilse", "slept"]))
        try reader.keep(.kind("Tobbin", .person, in: world), .notAName("Grelk", in: world))
        try await wait { reader.isAtRest }
        #expect(reader.reading!.spellings.contains("Tobbin") && !reader.reading!.spellings.contains("Grelk"))
        await reader.close()
    }

    /// In a first chapter nearly every name is there once.
    @Test func aNameWrittenOnceIsNoMistakeUnlessItLooksLikeAnother() async throws {
        let text = "Everyone liked Marrek. Nobody came to Vostrel River. They slept in Tarn-Ostrik. Then Marrke laughed. Marrek sat down."
        let names = [Suggestion.Name("Marrek", .person), .init("Marrke", .person), .init("Vostrel River", .place), .init("Tarn-Ostrik", .place)]
        let reader = try await open([text], names), known = reader.reading!.spellings
        #expect(known.isSuperset(of: ["Marrek", "Vostrel", "River", "Tarn-Ostrik", "Tarn", "Ostrik"]))
        #expect(!known.contains("Marrke"))
        await reader.close()
    }

    /// "The Fenns" looks like a slip of "Fenn", and is more than one of them.
    @Test func aFamilyIsNoSlipOfItsName() async throws {
        let text = "Everyone liked Tobin Varrol. Tobin Varrol sat down. Nobody visited the Varrols. Nobody liked Varrul."
        let reader = try await open([text], [.init("Tobin Varrol", .person), .init("Varrols", .person), .init("Varrul", .person)])
        let known = OwnWords(reader.reading!.spellings)
        #expect(known.contains("Varrols") && known.contains("Varrols’") && !known.contains("Varrul"))
        await reader.close()
    }

    /// Whoever checks spelling asks the session. It hears of names from a finished reading, and of nothing while somebody types.
    @Test func theSpellingCheckerKnowsTheNamesTheBookKnows() async throws {
        let reader = try await open(["Everyone liked Ilse Brandtov. Ilse Brandtov slept. Then Grelk laughed. Grelk sat down."], ["Ilse Brandtov", "Grelk", "Marrek"].map { .init($0, .person) })
        let session = reader.session, names = session.knownWords, world = session.project.worlds[0].id, section = session.project.outline.all[0]
        #expect(["Ilse", "Brandtov", "Brandtov’s", "Brandtov's", "Brandtovs", "Brandtovs’", "BRANDTOV", "Grelk", "Grelk’s"].allSatisfy(names.contains))
        #expect(!names.contains("slept") && !names.contains("Marrek"))
        // Not a name is an answer like any other, and so is taking it back.
        try reader.keep(.notAName("Grelk", in: world))
        try await wait { reader.isAtRest }
        #expect(!names.contains("Grelk") && !names.contains("Grelk’s") && names.contains("Ilse"))
        session.undo()
        try await wait { reader.isAtRest }
        #expect(names.contains("Grelk’s"))

        final class Ear { var heard = 0 }
        let ear = Ear()
        names.observe(ear) { [unowned ear] _ in ear.heard += 1 }
        for (at, letter) in "Everyone liked Marrek. Marrek slept. ".enumerated() {
            try session.type(String(letter), replacing: at..<at, in: section)
            #expect(ear.heard == 0 && !names.contains("Marrek"))
        }
        try await wait { reader.isAtRest }
        #expect(ear.heard == 1 && names.contains("Marrek’s"))
        // What changes no name is not even heard.
        try session.type("It rained. ", replacing: 0..<0, in: section)
        try await wait { reader.isAtRest }
        #expect(ear.heard == 1)
        // What the author says to ignore is no answer about the story, so nothing is read again for it.
        try session.ignoreSpelling(of: ["vlenn"])
        #expect(reader.isCurrent && reader.isAtRest && ear.heard == 2 && names.contains("vlenns"))
        await reader.close()
    }

    @Test func twoPeopleWithOneName() async throws {
        let reader = try await open(["Anna sang.", "Anna slept."], [.init("Anna", .person)])
        let anna = try #require(reader.reading?.record.entities.first)
        var both = try #require(reader.separation(of: anna.id))
        both.say(1, at: [1])
        let other = try reader.keep(both)[1]
        try await wait { reader.isAtRest }
        #expect(reader.reading!.record.entities.count == 2 && reader.reading!.entity(other)?.mentions.map(\.section) == [chapter(1, of: reader)])
        #expect(reader.reading!.entity(anna.id)?.mentions.count == 1)
        await reader.close()
    }

    /// A card can stay open while the book is read again. Then the words it speaks of are in neither the text nor the reading.
    @Test func anAnswerFromAnEarlierReadingIsNotKeptAboutOtherWords() async throws {
        let reader = try await open(["Tom looked at Mara. Her hair was red."], [.init("Tom", .person), .init("Mara", .person)])
        let question = try #require(reader.questions.first(where: isWhose)), reply = Reply.one(question.about[0]), asked = try #require(question.passages.first)
        try reader.session.type("other", replacing: asked.range, in: chapter(0, of: reader))
        try await wait { reader.isAtRest }
        let before = reader.session.project
        #expect(reader.place(of: asked).passage == nil)
        #expect(throws: AnswerProblem.wordsChanged) { try reader.answer(question, reply) }
        #expect(reader.session.project == before)
        await reader.close()
    }

    @Test func anAnswerAboutWordsThatAreGoneIsNotKept() async throws {
        let reader = try await open(["Tom looked at Mara. Her hair was red."], [.init("Tom", .person), .init("Mara", .person)])
        let question = try #require(reader.questions.first(where: isWhose)), reply = Reply.one(question.about[0])
        try reader.answer(question, reply)
        try await wait { reader.isAtRest }
        #expect(reader.reading!.lostAnswers.isEmpty)
        try reader.session.type("", replacing: 0..<(reader.session.project.sections[chapter(0, of: reader)]!.length - 1), in: chapter(0, of: reader))
        #expect(throws: AnswerProblem.wordsChanged) { try reader.answer(question, reply) }
        try await wait { reader.isAtRest }
        let lost = try #require(reader.reading?.lostAnswers.first)
        try reader.forget(lost.id)
        try await wait { reader.isAtRest }
        #expect(reader.reading!.lostAnswers.isEmpty && reader.session.project.decisions.isEmpty)
        await reader.close()
    }

    // MARK: Cards stay

    /// Two cards become one, and the one that was open leads to the other.
    @Test func aCardKeepsItsPlaceAndItsIdentity() async throws {
        let reader = try await open(
            ["Oskar Lind sang. Bess Ardle poured the tea. Lizzie Ardle slept."],
            [.init("Oskar Lind", .person), .init("Bess Ardle", .person), .init("Lizzie Ardle", .person)]
        )
        func labels() -> [String] { reader.reading!.order.map { reader.reading!.entity($0)!.label } }
        #expect(labels() == ["Oskar Lind", "Bess Ardle", "Lizzie Ardle"])
        let bess = reader.reading!.order[1], lizzie = reader.reading!.order[2]
        // Now the story meets them in another order, with somebody new between.
        try reader.session.type("Lizzie Ardle and Bess Ardle came in. ", replacing: 0..<0, in: chapter(0, of: reader))
        try await wait { reader.isAtRest }
        #expect(labels() == ["Oskar Lind", "Bess Ardle", "Lizzie Ardle"])
        #expect(reader.reading!.order[1...2] == [bess, lizzie])
        try reader.keep(.same("Bess Ardle", "Lizzie Ardle", in: reader.session.project.worlds[0].id))
        try await wait { reader.isAtRest }
        #expect(labels().count == 2 && reader.reading!.entity(bess) != nil && reader.reading!.entity(bess) == reader.reading!.entity(lizzie))
        reader.session.undo()
        try await wait { reader.isAtRest }
        #expect(reader.reading!.entity(bess)?.label == "Bess Ardle" && reader.reading!.entity(lizzie)?.label == "Lizzie Ardle")
        await reader.close()
    }

    @Test func somebodyConfirmedNoLongerDependsOnThisMac() async throws {
        let reader = try await open(["Oskar Lind sang. Oskar slept."], [.init("Oskar Lind", .person), .init("Oskar", .person, sameAs: "Oskar Lind")])
        let oskar = try #require(reader.reading?.order.first)
        try reader.confirm(oskar, as: .person)
        try reader.confirm(oskar, as: .person)
        let item = try #require(reader.session.project.item(oskar))
        // "Oskar" is only likely his, so it is not the author's word.
        #expect(item.name == "Oskar Lind" && item.otherNames.isEmpty && item.foundAs == .person && reader.session.project.items.count == 1)
        let without = try await readingFromNothing(reader.session.project, nil)
        #expect(without.entity(oskar)?.mentions.isEmpty == false)
        await reader.close()
    }

    @Test func whatIsConfirmedIsWhatTheAuthorSaysItIs() async throws {
        let reader = try await open(["They spoke of Ostrey. Then Ostrey was gone."], [.init("Ostrey", .person), .init("Ostrey", .place)])
        let ostrey = try #require(reader.reading?.order.first)
        #expect(reader.reading?.entity(ostrey)?.kind == .unknown)
        try reader.confirm(ostrey, as: .place)
        #expect(reader.session.project.item(ostrey)?.foundAs == .place && reader.session.undoName == "Add place")
        try await wait { reader.isAtRest }
        #expect(reader.reading?.entity(ostrey)?.kind == .known(.place) && reader.questions.isEmpty)
        await reader.close()
    }

    // MARK: Following

    @Test func passagesFollowTheirWords() async throws {
        let text = "Mara had red hair. Tom sang. Mara slept."
        let reader = try await open([text, "Tom came back."], []), session = reader.session, id = chapter(0, of: reader)
        let block = session.project.sections[id]!.blocks[0].id
        func passage(_ words: String, last: Bool = false) -> Passage {
            let range = text.range(of: words, options: last ? .backwards : [])!
            return session.project.passage(in: block, range.lowerBound.utf16Offset(in: text)..<range.upperBound.utf16Offset(in: text))!
        }
        let red = passage("red hair"), tom = passage("Tom"), first = passage("Mara"), last = passage("Mara", last: true)
        func now(_ passage: Passage) -> (words: String, start: Int, isSame: Bool, isAgain: Bool)? {
            let place = reader.place(of: passage)
            return place.passage.map { ($0.quote.string, $0.range.lowerBound, $0.block == block, place.isBeingReadAgain) }
        }
        #expect(now(red)! == ("red hair", 9, true, false))
        // Before it, and after it.
        try session.type("Once ", replacing: 0..<0, in: id)
        #expect(now(red)! == ("red hair", 14, true, true) && now(last)! == ("Mara", 34, true, true))
        // Return, right before "Tom". What follows is another paragraph now.
        try session.change("Return") { project, ids in try project.splitBlock(at: 24, in: id, ids: &ids); return nil }
        #expect(now(red)! == ("red hair", 14, true, true) && now(tom)! == ("Tom", 0, false, true) && now(last)! == ("Mara", 10, false, true))
        // The words themselves.
        try session.type("grey", replacing: 14..<17, in: id)
        #expect(now(red) == nil && now(first)! == ("Mara", 5, true, true) && now(tom)?.words == "Tom")
        for _ in 0..<3 { session.undo() }
        #expect(now(red)! == ("red hair", 9, true, false) && now(last)! == ("Mara", 29, true, false))
        // Another chapter goes to the front, and this one is as it was.
        try session.change("Move") { project, _ in try project.moveSection(chapter(1, of: reader), to: .body, at: 0); return nil }
        #expect(now(red)! == ("red hair", 9, true, false))
        await reader.close()
    }
}
