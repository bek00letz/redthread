import ProjectModel
import StoryMemory
import StoryTime
import Testing

/// What follows when a date or an age changes.
struct ChangeTests {
    private func timeline(_ story: Story, _ answers: (Story, StoryRecord) -> [TimeAnswer] = { _, _ in [] }) async -> Timeline {
        let record = await story.record(["Ada", "Bo"])
        return Timeline(TimeReader().read(story.project, record: record), answers: answers(story, record))
    }

    private func words(_ items: [Consequences.Item]) -> [String] { items.map { $0.passage?.quote.string ?? "birth" } }

    static let lock = """
        It rained on Monday, 3 April 1911, and Ada was nine. Three days later it snowed.

        The war began in 1914. “It was 1899,” said Bo. In 1920 the lock closed.

        Ada was born in 1902. On 29 February 1912 it opened again.
        """

    @Test func movingTheAnchor() async throws {
        let story = try Story(Self.lock), timeline = await timeline(story), world = story.project.worlds[0].id
        let result = try #require(timeline.consequences(of: .anchor(in: world, to: StoryDate(1924))))
        #expect(words(result.needsAuthor) == ["Monday, 3 April 1911", "1920", "1902", "29 February 1912"])
        #expect(result.needsAuthor.map(\.reasons) == [[.date, .weekday], [.date], [.date], [.noSuchDay]])
        #expect(words(result.movesAlong) == ["nine", "Three days later", "birth"])
        #expect(words(result.undecided) == ["1914", "1899"] && result.undecided.map(\.reasons) == [[.mayBeHistory], [.said]])
        #expect(result.timeline.place(story.passage("Three days")) == "1924-04-06" && result.timeline.place(story.passage("1920")) == "1933")
        #expect(result.needsAuthor.last?.after.description == "1925-02-28")
        for impossible in [StoryDate(1924, 13), StoryDate(1924, 4, 31), StoryDate(month: 5)] {
            #expect(timeline.after(.anchor(in: world, to: impossible)) == nil)
        }
    }

    @Test func realHistoryStays() async throws {
        let story = try Story("It rained on 3 April 1911. Ada was nine.\n\nThe war began in 1914. Two years later it snowed.\n\nAda was born in 1902. They liked Ada.")
        let timeline = await timeline(story) { story, record in
            [.realHistory(story.passage("1914")), .realHistory(story.passage("1902"))]
        }
        let result = try #require(timeline.consequences(of: .anchor(in: story.project.worlds[0].id, to: StoryDate(1924))))
        #expect(words(result.stays) == ["1914", "1902"] && result.undecided.isEmpty)
        #expect(result.timeline.place(story.passage("Two years")) == "1916")
        // Born in 1902 for good, so she is no longer nine.
        #expect(result.needsAuthor.map(\.reasons) == [[.date], [.age]])
    }

    @Test func makingHerEleven() async throws {
        let story = try Story("In 1911 Ada was nine. In 1916 Ada was fourteen.\n\nAda was born in 1902. When Ada was thirty, it burned. They liked Ada.")
        let timeline = await timeline(story), nine = try #require(timeline.moment(at: story.passage("nine"))?.expression)
        let result = try #require(timeline.consequences(of: .age(nine.id, to: 11)))
        #expect(words(result.needsAuthor) == ["nine", "fourteen", "1902"])
        #expect(result.needsAuthor.map(\.reasons) == [[.age], [.age], [.birth]])
        #expect(words(result.movesAlong) == ["thirty", "birth"] && result.stays.isEmpty && result.undecided.isEmpty)
        #expect(timeline.consequences(of: .age(nine.id, to: 9))?.needsAuthor == [])
    }

    @Test func movingOneDateLeavesTheOthers() async throws {
        let story = try Story("It rained on 3 April 1911.\n\nIt snowed on 5 May 1912. Two days later it burned.")
        let timeline = await timeline(story), may = try #require(timeline.moment(at: story.passage("5 May 1912"))?.expression)
        let result = try #require(timeline.consequences(of: .date(may.id, to: StoryDate(1913, 6, 5))))
        #expect(words(result.needsAuthor) == ["5 May 1912"] && words(result.movesAlong) == ["Two days later"])
        #expect(result.timeline.place(story.passage("Two days")) == "1913-06-07" && result.timeline.place(story.passage("3 April")) == "1911-04-03")
    }

    @Test func movingByDaysTouchesDatesWithoutAYear() async throws {
        let story = try Story("It rained on 3 April 1911. On Friday, 7 April it snowed.")
        let timeline = await timeline(story), world = story.project.worlds[0].id
        let years = try #require(timeline.consequences(of: .anchor(in: world, to: StoryDate(1912))))
        #expect(years.needsAuthor.map(\.reasons) == [[.date], [.weekday]])
        let days = try #require(timeline.consequences(of: .anchor(in: world, to: StoryDate(1911, 4, 5))))
        #expect(words(days.needsAuthor) == ["3 April 1911", "Friday, 7 April"] && days.needsAuthor.map(\.reasons) == [[.date], [.date, .weekday]])
        #expect(days.timeline.place(story.passage("7 April")) == "1911-04-09")
    }

    @Test func inAMemoirDatesAreReal() async throws {
        let story = try Story(["It rained on 3 April 1911. Two days later it snowed. In 1920 the lock closed."], form: .memoir)
        let timeline = await timeline(story)
        let result = try #require(timeline.consequences(of: .anchor(in: story.project.worlds[0].id, to: StoryDate(1912))))
        #expect(words(result.needsAuthor) == ["3 April 1911"] && words(result.movesAlong) == ["Two days later"] && words(result.stays) == ["1920"])
    }

    @Test func theAuthorsBirthDatesMoveUnlessTheyAreReal() async throws {
        let story = try Story("It rained on 3 April 1911. They saw Ada and Bo."), world = story.project.worlds[0].id
        let record = await story.record(["Ada", "Bo"]), ids = record.entities.map(\.id)
        try #require(ids.count == 2)
        let answers: [TimeAnswer] = [.born(ids[0], StoryDate(1902, 2, 28), isReal: false, in: world), .born(ids[1], StoryDate(1870), isReal: true, in: world)]
        let timeline = Timeline(TimeReader().read(story.project, record: record), answers: answers)
        let result = try #require(timeline.consequences(of: .anchor(in: world, to: StoryDate(1924))))
        #expect(result.answers == [.born(ids[0], StoryDate(1915, 2, 28), isReal: false, in: world), answers[1]])
    }

    /// Moving the anchor and moving it back gives exactly what was there before.
    @Test func thereAndBackAgain() async throws {
        var dice = Dice(seed: 21), moves = 0
        for seed in 0..<120 {
            let story = try RandomTests.story(&dice), record = await story.record(RandomTests.names)
            let reading = TimeReader().read(story.project, record: record)
            let timeline = Timeline(reading, answers: RandomTests.answers(reading, record, &dice))
            for (world, anchor) in timeline.anchors {
                let words = try #require(timeline[anchor]?.expression?.meaning)
                guard case .date(let date) = words, date.exists, let year = date.year else { continue }
                let new = StoryDate(year + Int.random(in: -300...300, using: &dice), Int.random(in: 1...12, using: &dice), Int.random(in: 1...28, using: &dice))
                let there = try #require(timeline.after(.anchor(in: world, to: new))), byYears = try #require(timeline.after(.anchor(in: world, to: StoryDate(year + 13))))
                #expect(there.moments.map(\.id).filter { if case .words = $0 { true } else { false } }
                    == timeline.moments.map(\.id).filter { if case .words = $0 { true } else { false } })
                #expect(there.after(.anchor(in: world, to: date)) == timeline, "story \(seed)")
                #expect(byYears.after(.anchor(in: world, to: StoryDate(year))) == timeline, "story \(seed)")
                #expect(there != timeline || new == date)
                #expect(timeline.consequences(of: .anchor(in: world, to: date))?.needsAuthor == [], "no change, nothing to do")
                moves += 1
            }
        }
        #expect(moves > 60)
    }
}
