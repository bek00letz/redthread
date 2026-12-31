import Foundation
import ProjectModel
import StoryMemory
import StoryTime
import Testing

/// What could be a date and was not understood is on no timeline and raises no question, but moving the story names it.
struct UnreadTests {
    static func timeline(_ story: Story, _ answers: [TimeAnswer] = []) async -> (reading: TimeReading, timeline: Timeline) {
        let reading = TimeReader().read(story.project, record: await story.record(["Ada", "Bo"]))
        return (reading, Timeline(reading, answers: answers))
    }

    /// What is undecided once a story of 2035 is moved to 2044.
    private func undecided(_ text: String, form: FormID = .novel, from: String = "2035", to: StoryDate = StoryDate(2044)) async throws -> [String] {
        let story = try Story(["It was \(from). They liked Ada and Bo.\n\n" + text], form: form), found = await Self.timeline(story).timeline
        let result = try #require(found.consequences(of: .anchor(in: story.project.worlds[0].id, to: to)))
        #expect(found.mismatches.isEmpty)
        return result.undecided.map { $0.passage!.quote.string }
    }

    @Test(arguments: [
        ("They had 2040 in mind.", ["2040"]), ("Berlin, 2036: nobody came.", ["2036"]), ("Her 2031 diary was gone.", ["2031"]),
        ("They planned it for twenty forty and forgot.", ["twenty forty"]), ("In 2040 Mill Lane was flooded.", ["2040"]),
        ("“2040, perhaps,” said Bo.", ["2040"]), ("It closed on 12.04.2036 at last.", ["2036"]), ("It was as cold as in '32.", ["32"]),
        ("Back in the nineties it rained.", ["nineties"]), ("They liked the roaring twenties.", ["twenties"]),
        ("They came by 2036 roads and tracks.", ["2036"]),
    ])
    func isListedWhenTheStoryMoves(_ text: String, _ words: [String]) async throws {
        #expect(try await undecided(text) == words)
    }

    /// A weekday never stops being true, and a month only when the move isn't whole years.
    @Test func monthsAndWeekdaysOnlyWhenTheyCanBreak() async throws {
        let text = "On Monday it rained. April had been cold. Monday’s bread was hard. “In May,” said Bo. “On Friday, 7 June,” said Ada. “On 29 February,” said Bo."
        #expect(try await undecided(text) == ["Friday, 7 June", "29 February"])
        #expect(try await undecided(text, from: "3 May 2035", to: StoryDate(2044, 5, 3)) == ["Friday, 7 June", "29 February"])
        for to in [StoryDate(2044, 6, 3), StoryDate(2035, 5, 9)] {
            #expect(try await undecided(text, from: "3 May 2035", to: to) == ["April", "May", "Friday, 7 June", "29 February"])
        }
    }

    /// Once a rule understands the year, the words need the author, and the age beside it is known.
    @Test func aYearAtTheStartOfASentence() async throws {
        let story = try Story("It was 2035. They liked Ada.\n\nBy 2040 nobody remembered the bridge. Ada, now forty-six, still did.")
        let found = await Self.timeline(story).timeline
        let result = try #require(found.consequences(of: .anchor(in: story.project.worlds[0].id, to: StoryDate(2044))))
        #expect(result.needsAuthor.map { $0.passage!.quote.string } == ["2035", "2040"] && result.undecided.isEmpty)
        #expect(result.movesAlong.map { $0.passage?.quote.string } == ["forty-six", nil])
    }

    @Test(arguments: [
        ("He lived at 1911 Mill Lane.", OtherUse.house), ("They fed 1900 people.", .amount), ("They took Flight 2035 home.", .label),
        ("He paid 1850 for the boat.", .money), ("She slept in Room 1812.", .label), ("It cost $1911.", .money), ("It cost 1911 francs.", .money),
        ("It took 2000 years.", .amount), ("It rose by 1950%.", .amount), ("It lay at No. 1911.", .label), ("It weighed 1911.5 or so.", .amount),
        ("By 1900 metres they were cold.", .amount),
    ])
    func aNumberThatIsClearlySomethingElseIsLeftOut(_ text: String, _ use: OtherUse) async throws {
        let story = try Story(text), found = await Self.timeline(story)
        #expect(found.reading.unread.map(\.otherUse) == [use] && found.timeline.moments.isEmpty)
        #expect(try await undecided(text) == [])
    }

    @Test func whatCannotBeAYearOfTheStoryIsLeftOut() async throws {
        #expect(try await undecided("They had 1400 in mind.") == [])
        #expect(try await undecided("May I come in? They were in their thirties.") == [])
        #expect(try await undecided("They had 2040 in mind.", form: .memoir) == [], "a memoir doesn't move")
    }

    /// One answer is enough to make it a date, or to be rid of it.
    @Test func theAuthorDecides() async throws {
        let story = try Story("It was 2035.\n\nThey had 2040 in mind."), number = story.passage("2040")
        #expect(await Self.timeline(story).timeline.moment(at: number) == nil)
        for (answer, isThere) in [(TimeAnswer.notADate(number), false), (.realHistory(number), true)] {
            let after = await Self.timeline(story, [answer]).timeline
            #expect(after.unplacedAnswers.isEmpty && (after.moment(at: number)?.judgement.certainty == .certain) == isThere)
            let result = try #require(after.consequences(of: .anchor(in: story.project.worlds[0].id, to: StoryDate(2044))))
            #expect(result.undecided.isEmpty && result.stays.count == (isThere ? 1 : 0))
        }
    }

    @Test func everydayReadingLeavesItAlone() async throws {
        let story = try Story("It was 2035. Ada was nine.\n\nThey had 2040 in mind. Two years later it rained. April had been cold.")
        let found = await Self.timeline(story)
        #expect(found.reading.unread.map(\.passage.quote.string) == ["2040", "April"])
        #expect(found.timeline.openDistances.isEmpty && found.timeline.place(story.passage("Two years")) == "2037")
        #expect(found.timeline.moments.compactMap { $0.expression?.passage.quote.string } == ["2035", "nine", "Two years later"])
    }

    /// Any number with four digits near the years of the story is in one of the lists, or says why it isn't.
    @Test func noYearIsEverForgotten() async throws {
        let before = ["in", "by", "Room", "paid", "the", "about", "and", "Ada was", "On 3 April", "On 30 February", "May", "No.", "$", "(", "“", "had",
                      "since the", "of", "", "Bo left", "12.", "3/4/", "#", "Monday,", "‘", "with", "born in", "twenty", "’"]
        let after = ["people", "Mill Lane", "nobody", "had", ".", ",", "metres", "Ada", "%", "years later", "AD", "BC", "to be exact", ")", "”",
                     "’s end", "–", "/12", "or so", "books", "", "was cold", ".5", ",500", "and Bo died"]
        var dice = Dice(seed: 31), listed = 0, leftOut = 0
        for seed in 0..<120 {
            let paragraphs = (0..<4).map { _ in
                (0..<3).map { _ in
                    let space = Bool.random(using: &dice) ? " " : "", year = Int.random(in: 1700...2100, using: &dice)
                    return "Then \(before.randomElement(using: &dice)!) \(year)\(space)\(after.randomElement(using: &dice)!)"
                }.joined(separator: ". ") + ". " + RandomTests.text(&dice)
            }
            let story = try Story([(["It rained on 3 April 1911."] + paragraphs + ["They liked Ada and Bo."]).joined(separator: "\n\n")])
            let (reading, timeline) = await Self.timeline(story)
            let result = try #require(timeline.consequences(of: .anchor(in: story.project.worlds[0].id, to: StoryDate(1924))))
            let lists = [result.movesAlong, result.needsAuthor, result.stays, result.undecided].flatMap { $0.compactMap(\.passage) }
            let reasons = reading.unread.filter { $0.otherUse != nil }.map(\.passage)
            for block in story.project.sections.values.flatMap(\.blocks) {
                let text = block.plainText
                for match in text.matches(of: /[\p{L}\p{N}]+/) {
                    guard match.output.count == 4, let year = Int(match.output), abs(year - 1911) <= Timeline.yearsAround else { continue }
                    let low = match.range.lowerBound.utf16Offset(in: text)
                    func covers(_ passages: [Passage]) -> Bool {
                        passages.contains { $0.block == block.id && $0.range.overlaps(low..<low + 4) }
                    }
                    #expect(covers(lists) || covers(reasons), "story \(seed), \(match.output) in “\(text)”")
                    if covers(lists) { listed += 1 } else { leftOut += 1 }
                }
            }
            #expect(Set(result.undecided.map(\.id)).count == result.undecided.count)
        }
        #expect(listed > 100 && leftOut > 20)
    }
}
