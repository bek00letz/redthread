import ProjectModel
import StoryMemory
import StoryTime
import Testing

/// Text and answers put together at random, to look for a rule that breaks.
struct RandomTests {
    static let names = ["Ada", "Bo Dahl", "May", "Will", "August Lind"]

    /// Sentences with and without sense. Whatever they say, the rules below must hold.
    static func text(_ dice: inout Dice) -> String {
        let words = ["in", "on", "the", "May", "March", "was", "nine", "she", "Ada", "1911", "3", "April", "years", "later", "before", "after",
                     "born", "left", "arrived", "that", "winter", "of", "twenty", "one", "hundred", "and", "“", "”", ",", ".", "I", "at", "forties",
                     "her", "Monday", "first", "a", "week", "next", "day", "1890s", "ago", "BC", "/", "10", ":", "’", "29", "February", "same", "war"]
        func pick(_ list: [String]) -> String { list.randomElement(using: &dice)! }
        func number(_ range: ClosedRange<Int>) -> Int { Int.random(in: range, using: &dice) }
        return (0..<number(1...6)).map { _ in
            switch number(0...9) {
            case 0, 1: "On \(number(1...31)) \(pick(["February", "May", "December"])) \(number(1880...1930)) it rained."
            case 2, 3: "\(pick(["Three", "Two", "Twenty"])) \(pick(["days", "weeks", "months", "years"])) \(pick(["later", "before", "earlier"])), it snowed."
            case 4: "\(pick(names)) was \(number(2...90)) years old."
            case 5: "\(pick(names)) was born in \(number(1860...1925))."
            case 6: "When \(pick(names)) was \(pick(["nine", "thirty-four"])), it burned."
            case 7: "\(pick(["That winter", "The next day", "The same year", "In June"])) it burned."
            case 8: "“It was in \(number(1880...1930)),” said \(pick(names))."
            default: (0..<12).map { _ in pick(words) }.joined(separator: " ")
            }
        }.joined(separator: " ")
    }

    static func story(_ dice: inout Dice) throws -> Story {
        try Story((0..<3).map { _ in (0..<3).map { _ in text(&dice) }.joined(separator: "\n\n") } + ["Everyone liked \(names.joined(separator: " and "))."])
    }

    static func answers(_ reading: TimeReading, _ record: StoryRecord, _ dice: inout Dice) -> [TimeAnswer] {
        guard !reading.expressions.isEmpty else { return [] }
        return (0..<8).map { _ in
            let one = reading.expressions.randomElement(using: &dice)!, two = reading.expressions.randomElement(using: &dice)!
            switch Int.random(in: 0...9, using: &dice) {
            case 0: return .anchor(one.passage)
            case 1: return .realHistory(one.passage)
            case 2: return .notADate(one.passage)
            case 3, 4: return .sameTime(one.passage, two.passage)
            case 5 where !record.entities.isEmpty:
                return .born(record.entities.randomElement(using: &dice)!.id, StoryDate(1900), isReal: Bool.random(using: &dice), in: one.world)
            default: return .distance(one.passage, from: two.passage)
            }
        }
    }

    @Test func nothingIsCertainWithoutTheAuthor() async throws {
        var dice = Dice(seed: 11), found = 0
        for seed in 0..<150 {
            let story = try Self.story(&dice)
            let reading = TimeReader().read(story.project, record: await story.record(Self.names))
            let timeline = Timeline(reading)
            found += timeline.moments.count
            #expect(reading.expressions.allSatisfy { $0.judgement.certainty < .certain }, "story \(seed)")
            #expect(timeline.moments.allSatisfy { $0.judgement.certainty < .certain }, "story \(seed)")
            for expression in reading.expressions {
                let text = story.project.sections[expression.section]?.block(expression.passage.block)?.plainText.utf16
                let words = text.flatMap { String($0.dropFirst(expression.passage.range.lowerBound).prefix(expression.passage.range.count)) }
                #expect(words == expression.passage.quote.string, "the passage holds its words")
            }
        }
        #expect(found > 2000)
    }

    /// Whatever the author answers, following what a moment rests on always comes to an end.
    @Test func nothingDependsOnItself() async throws {
        var dice = Dice(seed: 12), links = 0
        for seed in 0..<150 {
            let story = try Self.story(&dice), record = await story.record(Self.names)
            let reading = TimeReader().read(story.project, record: record)
            let timeline = Timeline(reading, answers: Self.answers(reading, record, &dice))
            var done: Set<MomentID> = [], open: Set<MomentID> = []
            func visit(_ id: MomentID) -> Bool {
                if done.contains(id) { return true }
                guard open.insert(id).inserted, let moment = timeline[id] else { return false }
                links += moment.dependsOn.count
                guard moment.dependsOn.allSatisfy(visit) else { return false }
                done.insert(id)
                return true
            }
            #expect(timeline.moments.map(\.id).allSatisfy(visit), "story \(seed)")
        }
        #expect(links > 1000)
    }

    /// A reading that starts from the last one is the same as a first reading, and reads only what changed.
    @Test func oneChangedChapterIsReadAlone() async throws {
        var dice = Dice(seed: 13)
        for _ in 0..<30 {
            let story = try Self.story(&dice), reader = TimeReader(), record = await story.record(Self.names)
            let first = reader.read(story.project, record: record)
            var project = story.project
            var ids = IdentityMaker(dice)
            let chapter = project.outline.all[1]
            try project.type("On 3 April 1911 it rained. ", replacing: 0..<0, in: chapter, ids: &ids)
            let again = reader.read(project, record: record, previous: first)
            #expect(again.sectionsRead == 1 && again.expressions == reader.read(project, record: record).expressions)
            #expect(reader.read(project, record: record, previous: again).sectionsRead == 0)
        }
    }

    /// 100,000 words in forty chapters. The limits are generous, because the tests run unoptimised on a shared Mac.
    @Test func keepsUpWithALongBook() async throws {
        var dice = Dice(seed: 14)
        let filler = "The water stood in the lock and nobody spoke of it, because there was nothing to say that had not been said before. "
        let story = try Story((0..<40).map { _ in (0..<24).map { _ in Self.text(&dice) + " " + String(repeating: filler, count: 4) }.joined(separator: "\n\n") })
        #expect(story.project.wordCount > 100_000)
        let record = await story.record(Self.names), reader = TimeReader(), clock = ContinuousClock()
        var reading = TimeReading(), timeline = Timeline(TimeReading())
        let whole = clock.measure { reading = reader.read(story.project, record: record) }
        let build = clock.measure { timeline = Timeline(reading) }
        var project = story.project, ids = IdentityMaker(dice)
        try project.type("Then it rained. ", replacing: 0..<0, in: project.outline.all[20], ids: &ids)
        let again = clock.measure { reading = reader.read(project, record: record, previous: reading) }
        print("Long book: \(story.project.wordCount) words, \(timeline.moments.count) moments. Whole \(whole), timeline \(build), one chapter \(again)")
        #expect(reading.sectionsRead == 1 && whole < .seconds(30) && build < .seconds(5) && again < whole / 4)
    }
}
