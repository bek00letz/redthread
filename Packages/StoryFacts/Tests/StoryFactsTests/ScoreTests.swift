import Foundation
import LanguageModels
import PracticeFacts
import ProjectModel
import StoryFacts
import StoryMemory
import StoryTime
import Testing

struct ScoreTests {
    static let stories = ["first-story", "second-story"]

    @Test func scores() async throws {
        var lines = ["# Facts in the practice stories", ""]
        for name in Self.stories {
            let text = try PracticeText.story(name), record = await text.record()
            let timeline = Timeline(TimeReader().read(text.project, record: record))
            for (title, sorter) in [("Apple's model", try? Recorded(Recording.load(name)) as any PhraseSorter), ("plain code alone", nil)] {
                let reading = await FactReader(sorter: sorter).read(text.project, record: record, timeline: timeline)
                let score = Score(text, record, reading)
                lines += score.report("\(name), \(title)")
                #expect(score.falseAlarms.isEmpty, "\(name): a false alarm costs the author's trust")
                #expect(score.owners.wrong.isEmpty, "\(name): what isn't certain to be theirs is a question")
                #expect((reading.facts + reading.questions).allSatisfy { $0.judgement.certainty < .certain })
                if sorter == nil { #expect(!reading.report.isComplete) }
            }
        }
        let report = lines.joined(separator: "\n") + "\n"
        print(report)
        if let path = ProcessInfo.processInfo.environment["FACT_SCORES"], !path.isEmpty {
            try report.write(toFile: path, atomically: true, encoding: .utf8)
        }
    }

    /// Says what a careful reader marked, and who it is with the first words that name them. So this shows how much the checks let
    /// through of what is right, and not how good a model is.
    private struct CarefulReader: FactSuggester {
        let text: PracticeText
        let fingerprint = "careful", room = 100_000
        func facts(in question: FactQuestion) async throws -> [SaidFact] {
            text.marks.compactMap { mark in
                guard let names = text.names.first(where: { $0.who == mark.who })?.names,
                      let name = (question.people + question.places).first(where: { !Set($0).isDisjoint(with: names) })?.first else { return nil }
                return SaidFact(name, mark.kind, quote: mark.words, shownBy: name)
            }
        }
    }

    @Test(arguments: stories) func whatACarefulReaderFindsGetsThrough(_ name: String) async throws {
        let text = try PracticeText.story(name), record = await text.record(), reader = FactReader(sorter: nil, facts: CarefulReader(text: text))
        let alone = await reader.read(text.project, record: record), before = Score(text, record, alone, isReadWhole: true)
        var cache = alone.saidFacts
        for open in alone.openFacts { cache.keep(try await reader.ask(open), about: open) }
        let after = Score(text, record, await reader.read(text.project, record: record, saidFacts: cache), isReadWhole: true)
        #expect(after.falseAlarms.isEmpty && after.owners.wrong.isEmpty)
        // Where the book doesn't show who speaks, it is somebody's word and nobody knows whose.
        #expect(after.facts.wrong.count * 10 <= after.facts.right, "\(after.facts.wrong)")
        #expect(after.facts.right * 10 >= (after.facts.right + after.facts.asked + after.facts.missing.count) * 8 && after.facts.right > before.facts.right * 3 / 2, "\(after.facts.missing)")
    }

    @Test func trickSentences() async throws {
        let sorter = try? Recorded(Recording.load("single-sentences"))
        for (text, none) in try PracticeText.sentences() {
            let record = await text.record()
            let reading = await FactReader(sorter: sorter).read(text.project, record: record)
            let score = Score(text, record, reading), said = text.project.sections.values.first!.plainText
            for missing in score.facts.missing + score.pairs.missing { Issue.record("\(said)\nmissing: \(missing)\nfound: \(reading.facts.map(\.words.quote))") }
            for alarm in score.falseAlarms { Issue.record("\(said)\nfalse alarm: \(alarm)") }
            for mark in none {
                let id = record.entities.first { entity in text.names.contains { $0.who == mark.who && entity.names.map(\.text).contains($0.names[0]) } }?.id
                for fact in reading.facts where fact.owner == id.map(Who.item) && fact.saying == .told && fact.words.quote.string.contains(mark.words) {
                    Issue.record("\(said)\nshown as so: \(fact.words.quote)")
                }
            }
        }
    }
}
