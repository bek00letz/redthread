import Foundation
import ProjectModel
import StoryMemory
import StoryTime
import Testing

extension Timeline {
    func place(_ passage: Passage) -> String { moment(at: passage)?.placement.description ?? "nowhere" }
}

/// Where things are, what they rest on, what is asked, and the author's word.
struct TimelineTests {
    private func timeline(_ story: Story, _ names: [String] = [], _ answers: [TimeAnswer] = []) async -> Timeline {
        Timeline(TimeReader().read(story.project, record: await story.record(names)), answers: answers)
    }

    @Test func chapterOrderIsNoProof() async throws {
        let story = try Story("It rained on 3 April 1911.", "Two days later it snowed.")
        let open = await timeline(story)
        #expect(open.place(story.passage("Two days")) == "?")
        let date = try #require(open.moment(at: story.passage("3 April")))
        #expect(open.openDistances.map(\.candidates) == [[date.id]])

        let answer = TimeAnswer.distance(story.passage("Two days later"), from: story.passage("3 April 1911"))
        let settled = await timeline(story, [], [answer])
        #expect(settled.place(story.passage("Two days")) == "1911-04-05" && settled.openDistances.isEmpty)
        #expect(settled.moment(at: story.passage("Two days"))?.judgement.certainty == .likely, "the date itself was only found")
        let sure = await timeline(story, [], [answer, .anchor(story.passage("3 April 1911"))])
        #expect(sure.moment(at: story.passage("Two days"))?.judgement.certainty == .certain)
    }

    @Test func aStepBackInTimeMakesTheNextDistanceAQuestion() async throws {
        let story = try Story("It rained on 3 April 1911.\n\nIn 1899 the lock was dug. Two years later it opened.\n\nThe next day it snowed.")
        let found = await timeline(story)
        #expect(found.place(story.passage("Two years")) == "1901")
        #expect(found.place(story.passage("next day")) == "?" && found.openDistances.count == 1)
    }

    /// A story inside the story, and the same with memories: once a paragraph has stepped back, only what goes straight
    /// on from there is counted from there.
    @Test func afterAStepBackInsideAParagraphOnlyTheNextSentenceGoesOn() async throws {
        let book = try Story("It was 2035. Ada opened the book. In the book it was 1740, and the captain was thirty. Three years later he drowned. "
            + "She closed it. A week later she had finished it.\n\nThey liked Ada.")
        let found = await timeline(book, ["Ada"]), week = book.passage("week later")
        #expect(found.place(book.passage("Three years")) == "1743" && found.place(week) == "?")
        #expect(found.openDistances.map(\.passage) == [week])
        #expect(found.openDistances.first?.candidates == ["Three years", "2035"].compactMap { found.moment(at: book.passage($0))?.id })

        let memory = try Story("It was 2035. In 2020 Bo had died. A week later Ada left. In 2036 Ada came back. She slept. Two years later it rained.")
        let other = await timeline(memory, ["Ada", "Bo"])
        #expect(other.place(memory.passage("A week")) == "?", "told in another way")
        #expect(other.place(memory.passage("Two years")) == "2038", "the story has caught up")
    }

    @Test func anAgeAtADeathIsCountedFromIt() async throws {
        let story = try Story("Bo died in 2020, aged seventy.\n\nThey liked Bo."), found = await timeline(story, ["Bo"])
        #expect(found.place(story.passage("seventy")) == "2020" && found.moments.last?.placement.description == "1949-01-02..1950-12-31")
    }

    @Test func aStretchIsAsWideAsItsWords() async throws {
        let story = try Story("It rained on 3 April 1911. Two or three days later it snowed.\n\nIt rained on 3 April 1912. A year and a half later it snowed.")
        let found = await timeline(story)
        #expect(found.place(story.passage("Two or three")) == "1911-04-05..1911-04-06")
        #expect(found.place(story.passage("A year and a half")) == "1913-07-01..1914-01-31")
    }

    @Test func agoIsCountedFromNow() async throws {
        let story = try Story("It rained in 1911. In 1850 a wall had been built. Fifty years ago it fell.\n\nIt burned in 1920. In the eleventh century there was none. Three years later it snowed.")
        let found = await timeline(story)
        #expect(found.place(story.passage("Fifty years")) == "1861" && found.place(story.passage("Three years")) == "1923")
    }

    /// A whole novel by Jane Austen, 1813, in the public domain. It has nothing to ask about, and hardly a date.
    @Test func aNovelWithoutDatesIsLeftInPeace() async throws {
        let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../../Engine/Fixtures/pride-and-prejudice.txt")
        let story = try Story(String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n# "))
        let found = await timeline(story, ["Elizabeth", "Jane", "Lydia", "Mr. Darcy", "Mr. Bingley", "Charlotte", "Mr. Collins", "Mr. Wickham"])
        #expect(found.moments.count > 200 && found.mismatches.isEmpty && found.anchors.isEmpty)
    }

    @Test func leapYearsAndTheTurnOfTheCentury() async throws {
        let story = try Story("It rained on 28 February 1900. The next day it snowed.", "It rained on 28 February 1904. The next day it snowed.",
                              "It rained on 31 December 1899. Two days later it snowed.", "It rained on 31 January 1911. A month later it snowed.")
        let found = await timeline(story)
        #expect(found.place(story.passage("next day")) == "1900-03-01" && found.place(story.passage("next day", 1)) == "1904-02-29")
        #expect(found.place(story.passage("Two days")) == "1900-01-02" && found.place(story.passage("month later")) == "1911-02")
    }

    @Test func wrongWeekdaysAndDaysThatNeverWere() async throws {
        func reasons(_ text: String) async throws -> [Mismatch.Reason] { await timeline(try Story(text)).mismatches.map(\.reason) }
        #expect(try await reasons("They met on Tuesday, 3 April 1911.") == [.weekday])
        #expect(try await reasons("They met on Monday, 3 April 1911.") == [])
        #expect(try await reasons("They met on 3 April 1911. On Friday, 7 April they met again.") == [])
        #expect(try await reasons("They met on 3 April 1911. On Sunday, 9 April they met again. On Monday, 12 April they parted.") == [.weekday])
        // A Monday in the calendar used in Russia then, and a day only that calendar had.
        #expect(try await reasons("They met on Monday, 25 October 1899.") == [])
        #expect(try await reasons("They met on 29 February 1900.") == [])
        // Before calendars agreed there is nothing to compare with.
        #expect(try await reasons("They met on Monday, 3 April 1611.") == [])
        #expect(try await reasons("They met on 29 February 1925.") == [.noSuchDay])
        #expect(try await reasons("“It was Tuesday, 3 April 1911,” he said.") == [])
    }

    @Test func agesAndBirths() async throws {
        let names = ["Ada", "May"], tail = "\n\nEveryone liked Ada and May."
        func passages(_ text: String, _ answers: (Story) -> [TimeAnswer] = { _ in [] }) async throws -> [[String]] {
            let story = try Story(text + tail)
            return await timeline(story, names, answers(story)).mismatches.map { $0.passages.map(\.quote.string) }
        }
        #expect(try await passages("In 1920 Ada was twenty-five. Ada was born in 1902.") == [["1902", "twenty-five"]])
        #expect(try await passages("In 1920 Ada was eighteen. Ada was born in 1902.") == [])
        #expect(try await passages("In 1920 May was twenty-five. Ada was born in 1902.") == [])
        #expect(try await passages("In 1920 Ada was nine. In 1922 Ada was sixty.") == [], "over forty years apart is another Ada")
        #expect(try await passages("It was 1950.\n\nAda was seventeen in 1920 and nineteen in 1922. Ada was nine when it burned. Ada was born in 1902.") == [])
        #expect(try await passages("“In 1920 Ada was twenty-five,” he said. Ada was born in 1902.") == [])
        #expect(try await passages("She dreamed that in 1920 Ada was twenty-five. \n\nAda was born in 1902.") == [])
        #expect(try await passages("It was 1950.\n\nAda was four again. Ada was born in 1902.") == [], "1950 is a paragraph away")
        #expect(try await passages("In 1950 Ada remembered the flood. She was four. Ada was born in 1902.") == [])
        let fits = try await passages("In 1920 Ada was twenty-five. Ada was born in 1902.") { [.fits([$0.passage("1902"), $0.passage("twenty-five")])] }
        #expect(fits == [])
    }

    @Test func theAuthorsBirthDateWins() async throws {
        let story = try Story("In 1920 Ada was twenty-five.\n\nWhen Ada was nine, it burned.")
        let record = await story.record(["Ada"]), reading = TimeReader().read(story.project, record: record)
        let ada = try #require(record.entities.first), world = story.project.worlds[0].id
        let timeline = Timeline(reading, answers: [.born(ada.id, StoryDate(1902, 5, 1), isReal: false, in: world)])
        #expect(timeline[.birth(.item(ada.id))]?.judgement.certainty == .certain)
        #expect(timeline.place(story.passage("nine")) == "1911-05-01..1912-04-30")
        #expect(timeline.mismatches.map(\.passages.count) == [1])
    }

    @Test func arrivingBeforeLeaving() async throws {
        let text = "On 5 May 1911 it rained and they saw Ada. Ada went away and Ada left on 5 May 1911. She arrived on 3 May 1911."
        #expect(await timeline(try Story(text), ["Ada"]).mismatches.map(\.reason) == [.journey])
        let had = text.replacingOccurrences(of: "She arrived", with: "She had arrived")
        #expect(await timeline(try Story(had), ["Ada"]).mismatches == [])
    }

    @Test func worldsAreApart() async throws {
        let story = try Story(["It rained on 3 April 1911. Ada was nine.", "Two days later it snowed. In 1970 Ada was twenty."], form: .storyCollection)
        let found = await timeline(story, ["Ada"])
        #expect(found.anchors.count == 2 && found.mismatches.isEmpty)
        #expect(found.openDistances.map(\.candidates) == [[]], "nothing from another world is offered")
    }

    @Test func answersThatCannotHoldAreHandedBack() async throws {
        let story = try Story("It rained on 3 April 1911. Two days later it snowed. A week later the fire came.")
        let one = story.passage("Two days later"), two = story.passage("week later"), fire = story.passage("fire")
        let circle = TimeAnswer.distance(two, from: one), back = TimeAnswer.distance(one, from: two)
        let found = await timeline(story, [], [circle, back])
        #expect(found.unplacedAnswers == [back] && found.place(two) == "1911-04-09..1911-04-15")

        // The author's link turns a found one round, and the found one goes.
        let turned = await timeline(story, [], [back])
        #expect(turned.unplacedAnswers == [] && turned.place(two) == "?")

        // Any words can be a time.
        let burned = await timeline(story, [], [.sameTime(fire, two)])
        #expect(burned.place(fire) == burned.place(two) && burned.moment(at: fire)?.judgement.certainty == .likely)

        let gone = TimeAnswer.realHistory(Passage(block: one.block, range: 0..<3, quote: "Was"))
        #expect(await timeline(story, [], [gone]).unplacedAnswers == [gone])
        let removed = await timeline(story, [], [.notADate(story.passage("3 April 1911"))])
        #expect(removed.moment(at: story.passage("3 April")) == nil && removed.anchors.isEmpty)
        #expect(removed.place(one) == "?")
    }

    @Test func sameTimeWithDifferentDatesIsAsked() async throws {
        let story = try Story("The lock opened in 1911.", "The lock opened in 1912.")
        let found = await timeline(story, [], [.sameTime(story.passage("1911"), story.passage("1912"))])
        #expect(found.mismatches.map(\.reason) == [.notTheSameTime])
    }

    /// The practice story of the memory has two planted mistakes about time. Alone, the rules stay silent about both:
    /// one age stands far from its owner, and one date has no year. One answer is enough to ask about the second.
    @Test func oneAnswerIsEnoughToAskAboutAWrongWeekday() async throws {
        let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../../Fixtures/Stories/cut-rope")
        let story = try Story((1...9).map {
            try String(contentsOf: folder.appending(path: "chapter-0\($0).txt"), encoding: .utf8).trimmingCharacters(in: .newlines)
        })
        let names = ["Ilse Brandt", "Ilse", "Odo Farrow", "Odo", "Lena", "Marta Brandt", "Anton Brandt", "Anton"]
        #expect(await timeline(story, names).mismatches == [])
        let tuesday = story.passage("Tuesday, the tenth of October"), saturday = story.passage("third of October 1987, a Saturday")
        let settled = await timeline(story, names, [.distance(tuesday, from: saturday)])
        #expect(settled.mismatches == [Mismatch(reason: .weekday, passages: [tuesday, saturday])])
    }

    /// How a birth is written in the project's file.
    @Test func aPlainDateIsWrittenAndReadBack() {
        for text in ["1902", "1902-05", "1902-05-01", "-43", "-43-03-15"] { #expect(StoryDate(text: text)?.text == text) }
        for text in ["", "May 1902", "1902-5", "1902-13", "1902-02-30", "1902-05-01 "] { #expect(StoryDate(text: text) == nil, "\(text)") }
        for date in [StoryDate(month: 5), StoryDate(years: 1890...1899), StoryDate(years: 1902...1902, season: .winter)] { #expect(date.text == nil) }
    }
}
