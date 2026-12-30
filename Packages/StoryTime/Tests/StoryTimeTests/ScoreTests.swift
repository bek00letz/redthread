import Foundation
import ProjectModel
import StoryMemory
import StoryTime
import Testing

/// Scores the rules against the practice stories, in the form of docs/MEMORY.md. There are no answers from the author
/// here, so nothing may be certain.
struct ScoreTests {
    struct Tally {
        var right = 0, question = 0, wrong: [String] = [], missing: [String] = []
        var line: String { "| \(right) | \(wrong.count) | \(question) | \(missing.count) |" }
    }

    struct Score {
        var found = Tally(), places = Tally(), mismatches = Tally()
        var openDistances = 0
        /// How many of the `fine` ones were asked about.
        var fineAsked: [String] = []
    }

    static func score(_ story: Story, _ record: StoryRecord) -> Score {
        let timeline = Timeline(TimeReader().read(story.project, record: record))
        #expect(timeline.moments.allSatisfy { $0.judgement.certainty < .certain && ($0.expression?.judgement.certainty ?? .likely) < .certain })
        var score = Score()
        score.openDistances = timeline.openDistances.count

        /// The mark's name for a person of the memory.
        func name(_ who: Who?) -> String? {
            switch who {
            case .item(let id):
                let mentions = record.entity(id)?.mentions ?? []
                return story.people.first { person in
                    mentions.contains { $0.passage.block == person.passage.block && $0.passage.range.overlaps(person.passage.range) }
                }?.who
            case .narrator: return "narrator"
            case nil: return nil
            }
        }
        for mark in story.marks {
            let words = "“\(mark.passage.quote)”"
            guard let moment = timeline.moment(at: mark.passage), let expression = moment.expression else {
                score.found.missing.append(words)
                if mark.place != nil, mark.place != "?" { score.places.missing.append(words) }
                continue
            }
            let isLikely = expression.judgement.certainty == .likely
            if expression.meaning.description != mark.meaning || mark.who != nil && expression.who != nil && name(expression.who) != mark.who {
                if isLikely { score.found.wrong.append("\(words) read as \(expression.meaning)") } else { score.found.question += 1 }
            } else if isLikely, mark.who == nil || expression.who != nil {
                score.found.right += 1
            } else {
                score.found.question += 1
            }
            guard let place = mark.place else { continue }
            let text = moment.placement.description, isPlaced = moment.placement.days != nil || place == "after" || place == "before"
            if text == place || place == "?" && !isPlaced {
                if moment.judgement.certainty == .likely || place == "?" { score.places.right += 1 } else { score.places.question += 1 }
            } else if moment.placement.days != nil, moment.judgement.certainty == .likely {
                score.places.wrong.append("\(words) put at \(text), not \(place)")
            } else if moment.placement.days != nil || timeline.openDistances.contains(where: { $0.passage == expression.passage }) {
                score.places.question += 1
            } else {
                score.places.missing.append(words)
            }
        }
        for moment in timeline.moments {
            guard let expression = moment.expression, expression.judgement.certainty == .likely else { continue }
            let passage = expression.passage
            if !story.marks.contains(where: { $0.passage.block == passage.block && $0.passage.range.overlaps(passage.range) }) {
                score.found.wrong.append("“\(passage.quote)” is no time, read as \(expression.meaning)")
            }
        }

        let asked = timeline.mismatches.map { $0.passages }
        func covers(_ passages: [Passage], _ quote: String) -> Bool {
            let place = story.passage(quote)
            return passages.contains { $0.block == place.block && $0.range.overlaps(place.range) }
        }
        for quotes in story.wrong {
            if asked.contains(where: { passages in quotes.allSatisfy { covers(passages, $0) } }) {
                score.mismatches.right += 1
            } else {
                score.mismatches.missing.append(quotes.joined(separator: " and "))
            }
        }
        for passages in asked where !story.wrong.contains(where: { $0.allSatisfy { covers(passages, $0) } }) {
            score.mismatches.wrong.append(passages.map { "“\($0.quote)”" }.joined(separator: " and "))
        }
        score.fineAsked = story.fine.filter { quote in asked.contains { covers($0, quote) } }
        return score
    }

    @Test func scores() async throws {
        var lines = ["# Time in the practice stories", ""]
        for name in ["first-story", "second-story"] {
            let story = try Story.named(name)
            for (title, record) in [("people named by hand", await story.record()), ("without the memory", StoryRecord())] {
                let score = Self.score(story, record)
                lines += [
                    "### \(name), \(title)", "",
                    "| What | Likely, right | Likely, wrong | Question | Missing |", "|---|--:|--:|--:|--:|",
                    "| Words about time \(score.found.line)", "| Place on the timeline \(score.places.line)",
                    "| Planted mistakes asked about \(score.mismatches.line)", "",
                    "Only looks like a mistake, asked about: \(score.fineAsked.count) of \(story.fine.count). Open distances: \(score.openDistances).",
                ]
                for (title, tally) in [("Words", score.found), ("Places", score.places), ("Mistakes", score.mismatches)] {
                    lines += tally.wrong.map { "- \(title), wrong: \($0)" }
                    if !tally.missing.isEmpty { lines.append("- \(title), missing: \(tally.missing.joined(separator: ", "))") }
                }
                lines.append("")
                #expect(score.fineAsked.isEmpty && score.mismatches.wrong.isEmpty, "\(name): a wrong question costs the author's trust")
            }
        }
        let report = lines.joined(separator: "\n") + "\n"
        print(report)
        if let path = ProcessInfo.processInfo.environment["TIME_SCORES"], !path.isEmpty {
            try report.write(toFile: path, atomically: true, encoding: .utf8)
        }
    }
}
