import Foundation
import ProjectModel
import StoryMemory
import StoryTime
import Testing

/// Which scenes come before which, with and without a date. Every scene here is one chapter, unless it says otherwise.
struct OrderTests {
    private func order(_ chapters: [String], titles: [Int: String] = [:], _ answers: (Story) -> [TimeAnswer] = { _ in [] }) throws -> TimeOrder {
        var story = try Story(chapters)
        for (index, title) in titles {
            let id = story.project.outline.all[index]
            var header = story.project.sections[id]!.header
            header.title = ExactString(title)
            try story.project.setSection(ProjectSection(header: header, opening: story.project.sections[id]!.blocks))
        }
        return Timeline(TimeReader().read(story.project), answers: answers(story)).order
    }

    /// Each scene against the one before it: "<" comes after it, ">" before it, "=" on the same day and "?" nobody knows.
    private func signs(_ order: TimeOrder) -> String {
        zip(order.scenes, order.scenes.dropFirst()).map { one, next in
            switch order.relation(of: one.id, to: next.id) { case .before?: "<"; case .after?: ">"; case .sameDay?: "="; case nil: "?" }
        }.joined()
    }

    private func signs(_ chapters: String...) throws -> String { signs(try order(chapters)) }

    @Test func datesWithoutAYearHaveAnOrderAndNoDay() throws {
        let found = try order(["3 May. Ulm.—We left early.", "4 May.—Rain all day.", "Hill House, 9 May.—A quiet evening.", "June 2nd. Still no news."])
        #expect(signs(found) == "<<<")
        #expect(found.relation(of: found.scenes[3].id, to: found.scenes[0].id) == .after)
        #expect(found.scenes.allSatisfy { $0.days == nil && $0.step == nil && $0.judgement?.certainty == .likely })
        #expect(found.scenes.map { $0.words?.quote.string } == ["3 May", "4 May", "9 May", "June 2nd"])
        #expect(found.scenes[0].date == StoryDate(month: 5, day: 3))
    }

    @Test func oneYearIsEnoughForADiary() throws {
        let found = try order(["3 May 1893.—We left early.", "4 May.—Rain.", "28 December.—Snow.", "3 January.—Thaw."])
        #expect(found.scenes.map { $0.days?.lowerBound } == [StoryDate(1893, 5, 3), StoryDate(1893, 5, 4), StoryDate(1893, 12, 28), StoryDate(1894, 1, 3)].map { $0.days?.lowerBound })
        #expect(signs(found) == "<<<")
    }

    /// Several entries in one chapter without scenes.
    @Test func everyEntryHasItsDay() throws {
        let story = try Story("3 May 1893.—We left.\n\n5 May.—Rain.", "I dreamed of home.\n\n28 December.—Snow.\n\n2 January.—I dreamed of Ulm.\n\nOn 1 February it rained.\n\n3 June.—Sun.")
        let found = Timeline(TimeReader().read(story.project))
        func day(_ words: String) -> String { found.moment(at: story.passage(words))?.placement.description ?? "nowhere" }
        #expect(["5 May", "28 December", "2 January", "1 February", "3 June"].map(day) == ["1893-05-05", "1893-12-28", "1894-01-02", "1894-02-01", "1894-06-03"])
        #expect(found.mismatches.isEmpty)
        let moved = try #require(found.consequences(of: .anchor(in: story.project.worlds[0].id, to: StoryDate(1903))))
        #expect(moved.timeline.moment(at: story.passage("3 June"))?.placement.description == "1904-06-03")
        #expect(moved.movesAlong.count == 5 && moved.needsAuthor.map(\.passage?.quote.string) == ["3 May 1893"])
    }

    /// Chapters that hold several entries: "Same day" is the day of the last one, and so is where the next date goes on from.
    @Test func chaptersOfSeveralEntries() throws {
        let found = try order([
            "Ada Hale’s diary.\n\n3 May 1893.—Rain.\n\n9 May.—Sun.\n\nTom Reed’s diary.\n\n6 May.—Fog.\n\n8 May.—Sun.", "Same day, later.—Still sun.",
            "Tom Reed’s diary, continued.\n\nNobody came.", "Ada Hale’s diary, continued.\n\nTom came.",
        ])
        #expect(found.scenes.map { $0.days?.lowerBound } == [StoryDate(1893, 5, 3).days?.lowerBound, StoryDate(1893, 5, 8).days?.lowerBound, nil, nil])
        #expect(signs(found) == "<<?")
    }

    @Test func aDiaryDoesNotGoBack() throws {
        // Eleven months later, or a page in the wrong place: nobody can tell.
        #expect(try signs("12 June.—Rain.", "3 May.—Sun.") == "?")
        #expect(try signs("28 December.—Snow.", "3 January.—Thaw.") == "<")
        #expect(try signs("28 February.—Snow.", "1 August.—Sun.", "3 January.—Thaw.") == "<?")
    }

    @Test func otherPapersMayGoBackALittle() throws {
        let found = try order(["Ada Hale’s diary.\n\n24 July.—Sun.", "1 August.—Rain.", "Letter, Tom Reed to Ada Hale.\n\n“20 July.\n\n“My dear Ada,\n\n“I am well.”", "Ada Hale’s diary.\n\n2 August.—Fog."])
        #expect(signs(found) == "<><")
        #expect(found.relation(of: found.scenes[2].id, to: found.scenes[0].id) == .before)
        #expect(found.relation(of: found.scenes[1].id, to: found.scenes[3].id) == .before)
        // Half a year back is no neighbour any more.
        #expect(try signs("Ada Hale’s diary.\n\n24 November.—Sun.", "Tom Reed’s diary.\n\n2 May.—Rain.") == "?")
    }

    @Test func papersThatGoOn() throws {
        #expect(try signs("Ada Hale’s diary.\n\n3 May.—Rain.", "Ada Hale’s diary—continued.\n\nWhen it stopped we left.") == "<")
        #expect(try signs("Tom Reed’s diary.\n\n3 May.—Rain.", "Ada Hale’s diary—continued.\n\nWhen it stopped we left.") == "?")
        #expect(try signs("The story told by the doctor.\n\nIt rained.", "The story continued by Tom.\n\nIt had rained.") == "?")
    }

    @Test func laterOnTheSameDay() throws {
        #expect(try order(["3 May 1893.—We left.", "Later.—We are lost."]).scenes[1].days == StoryDate(1893, 5, 3).days)
        #expect(try signs("3 May.—We left.", "Later.—We are lost.", "Midnight.—Nobody sleeps.", "4 May.—Found.") == "<<<")
        #expect(try signs("3 May, morning.—We left.", "3 May, 9 p. m.—We are lost.", "Same day, later.—Found.") == "<<")
        #expect(try signs("3 May, evening.—We left.", "3 May, 9 a. m.—We packed.") == ">")
        #expect(try signs("Evening. The dog barked.", "Morning. The dog slept.", "Noon. The dog ate.") == "<<")
        #expect(try signs("3 May, evening.—We left.", "9 a. m.—Still walking.", "4 May.—Found.") == "<=", "the night lies between")
        #expect(try signs("3 May, evening.—We left.", "Same day, morning.—We packed.") == "<", "the words don't fit, and the order counts")
        #expect(try signs("3 May.—We left.", "3 May.—She waited.") == "=", "two people on one day")
        #expect(try signs("3 May, midnight.—We left.", "3 May, 9 a. m.—We packed.") == "=", "either end of the day")
    }

    @Test func wordsThatCountFromTheSceneBefore() throws {
        #expect(try signs("They slept in the barn.", "The next morning they fell to work.") == "<")
        #expect(try signs("They slept in the barn.", "The bay looked smaller when I came on deck next morning.") == "<")
        #expect(try signs("They slept in the barn.", "All that night the wind blew.") == "<")
        #expect(try signs("They slept in the barn.", "Three days later the letter came.", "Some weeks later Ada left.") == "<<")
        #expect(try signs("They slept in the barn.", "It was not very long after this that the trouble began.") == "<")
        #expect(try signs("They slept in the barn.", "An hour later the bell rang.") == "<")
        #expect(try signs("They slept in the barn.", "Nine years earlier the barn was new.") == ">")
        #expect(try signs("They slept in the barn.", "“I hope,” said Ada at breakfast the next morning, “that it stops.”") == "<")
        for words in [
            "The morning after, it rained.", "On the morrow they left.", "The following Tuesday it rained.", "Three weeks passed.", "Two years had passed, and the barn was gone.",
            "A month went by before the letter came.", "Years passed.", "At the end of a fortnight she was well.", "After three days, they left.",
            "A few days after this visit, Tom called again.", "The day following, it rained.", "Half an hour later it rained.",
        ] { #expect(try signs("They slept in the barn.", words) == "<", "\(words)") }
        let found = try order(["They slept in the barn.", "Three days later the letter came."])
        let step = found.scenes[1].step
        #expect(step?.from == found.scenes[0].id && step?.kind == .later && step?.days == 3...3 && found.scenes[1].days == nil)
        #expect(found.scenes[0].judgement == nil)
    }

    @Test func whatIsSaidPlannedOrElsewhereIsNoOrder() throws {
        for words in [
            "“The next morning we left,” said Ada.", "Ada said that the next morning was worse.", "They would leave the next morning.",
            "He had promised to come the next day.", "She dreamed that the next day it snowed.", "If the next day was dry, they left.",
            "This morning it rained.", "Three days after the fire the letter came.", "The man who came the next day was old.",
            "They ate. The next morning was cold.", "Nobody had seen the barn that burned two years later.", "Soon after the wedding it rained.",
            "Later he was sorry.", "It was midnight.", "At nine they ate.", "That morning it rained.", "Nine years ago the barn was new.",
            "They slept until the next morning.", "Three weeks had passed since the fire.", "Two trains passed.", "The morning after the fire it rained.",
        ] { #expect(try ["?", "="].contains(signs("They slept in the barn.", words)), "\(words)") }
    }

    /// The order of the book is never taken for the order of the story.
    @Test func whereNothingIsSaidThereIsNoOrder() throws {
        #expect(try signs("They slept in the barn.", "Ada went home.", "In May it rained.") == "??")
        let found = try order(["3 May.—We left.", "Ada went home.", "The next morning it rained.", "6 May.—Found."])
        #expect(signs(found) == "?<?")
        #expect(found.relation(of: found.scenes[0].id, to: found.scenes[3].id) == .before)
        #expect(found.relation(of: found.scenes[0].id, to: found.scenes[2].id) == nil)
    }

    @Test func daysThatNobodyCountedMakeNoDay() throws {
        // The next morning after the week, and not the fourth of May.
        #expect(try signs("3 May.—We left. We stayed there for a week.", "The next morning it rained.", "6 May.—Found.") == "<?")
        #expect(try signs("3 May.—We left.", "The next morning it rained.", "6 May.—Found.") == "<<")
        #expect(try signs("3 May.—We left. Five days later we came back.", "The next morning it rained.", "6 May.—Found.") == "<>")
    }

    @Test func titlesCountWhereTheTextSaysNothing() throws {
        let found = try order(["Ada went home.", "Tom went home.", "3 May.—Rain.", "Bo went home."], titles: [0: "1940", 1: "Three days later", 2: "London, 1941", 3: "Midnight"])
        #expect(found.scenes[0].days == StoryDate(1940).days && found.scenes[0].words == nil)
        #expect(found.scenes[2].days == StoryDate(1941, 5, 3).days)
        #expect(signs(found) == "<<?")
        #expect(signs(try order(["Ada went home.", "Tom went home."], titles: [0: "12 June", 1: "13 June"])) == "<")
    }

    @Test func theAuthorsWordComesFirst() throws {
        let chapters = ["The barn burned.", "Ada went home.", "Two days later it snowed.", "3 May.—Rain.", "2 May.—Sun."]
        let found = try order(chapters) { [.distance($0.passage("Two days later"), from: $0.passage("burned"))] }
        #expect(found.scenes[2].step?.from == found.scenes[0].id && found.scenes[2].judgement?.certainty == .certain)
        #expect(found.relation(of: found.scenes[1].id, to: found.scenes[2].id) == nil)
        let none = try order(chapters) { [.notADate($0.passage("Two days later"))] }
        #expect(none.scenes[2].step == nil && none.scenes[2].words == nil)
    }

    @Test func scenesInOneChapterAndThoseWithoutAPlace() throws {
        var story = try Story("They slept.", "The next morning it rained."), ids = IdentityMaker(Dice(seed: 3))
        let id = story.project.outline.all[0]
        func scene(_ text: String...) -> ProjectScene {
            ProjectScene(id: ids.make(), blocks: text.map { TextBlock(id: ids.make(), text: ExactString($0)) })
        }
        let header = story.project.sections[id]!.header
        try story.project.setSection(ProjectSection(header: header, opening: [TextBlock(id: ids.make(), text: "Ada Hale’s diary.")], scenes: [
            scene("3 May.—Rain."), scene(""), scene("4 May.—Sun."),
        ]))
        let loose = try story.project.addSection(role: .chapter, in: .unplaced, ids: &ids)
        try story.project.setSection(ProjectSection(header: story.project.sections[loose]!.header, opening: [], scenes: [scene("The next day it ended.")]))
        let found = Timeline(TimeReader().read(story.project)).order
        #expect(found.scenes.count == 3 && signs(found) == "<<")
        #expect(found.scenes[0].id == .init(id, story.project.sections[id]!.scenes[0].id))
    }

    /// Whatever the words are, nothing comes before itself, and "before" is always the other side of "after".
    @Test func nothingComesBeforeItself() throws {
        var dice = Dice(seed: 11)
        let words = ["3 May.—Rain.", "7 May.—Rain.", "1 May 1911.—Rain.", "20 December.—Snow.", "Later.—Rain.", "The next day it rained.", "Two years earlier it rained.", "It rained.",
                     "Tom Reed’s diary.\n\n2 May.—Rain.", "Ada Hale’s diary.\n\n5 April.—Rain.", "Some days later it rained.", "That night it rained.", "In 1912 it rained.", "Morning.—Rain.", "Evening.—Rain.", "Same day, noon.—Rain.", "9 May, 3 p. m.—Rain."]
        for _ in 0..<40 {
            let found = try order((0..<14).map { _ in words.randomElement(using: &dice)! }), all = found.scenes.map(\.id)
            for one in all {
                #expect(found.relation(of: one, to: one) == nil)
                for two in all where found.relation(of: one, to: two) == .before {
                    #expect(found.relation(of: two, to: one) == .after)
                    for three in all where found.relation(of: two, to: three) == .before { #expect(found.relation(of: one, to: three) == .before) }
                }
            }
        }
    }
}
