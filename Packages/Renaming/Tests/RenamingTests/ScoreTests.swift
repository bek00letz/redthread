import Foundation
import ProjectModel
import Renaming
import Testing

/// Scores the rules against the practice stories, with the Mac's own tagger as in the app. One thing is a test and not only a score: no wrong change is sure.
struct ScoreTests {
    @Test("No wrong change is ever sure", .serialized, arguments: ["first-story", "second-story"])
    func score(_ name: String) async throws {
        let story = try Story.named(name), plan = await story.plan(Renamer())
        func entry(_ mark: Story.Mark, in list: [RenamePlan.Entry]) -> RenamePlan.Entry? {
            list.first { $0.place == mark.place && $0.range.overlaps(mark.range) }
        }
        var rows = "| What | Sure | Look at these | Left alone | Not listed |\n|---|--:|--:|--:|--:|\n", details = "", wrong = 0
        for (title, outcome) in [("Should change", Story.Outcome.changes), ("Only the author knows", .onlyTheAuthorKnows), ("Must not change", .stays)] {
            var counts = [0, 0, 0, 0]
            for mark in story.marks where mark.outcome == outcome {
                let lists = [plan.sure + plan.ownNotes, plan.look, plan.leftAlone], group = lists.firstIndex { entry(mark, in: $0) != nil } ?? 3
                counts[group] += 1
                let found = group < 3 ? entry(mark, in: lists[group]) : nil
                if group == 0, outcome != .changes || found?.new != mark.new { wrong += 1 }
                let isAsHoped = outcome == .changes ? group == 0 && found?.new == mark.new : outcome == .stays ? group > 1 : group == 1
                if !isAsHoped || found?.new != nil && mark.new != nil && found?.new != mark.new {
                    let reasons = found?.reasons.map { String("\($0)".prefix(60)) } ?? []
                    details += "- \(title): “\(mark.old)” is \(["sure", "to look at", "left alone", "not listed"][group]), “\(found?.new ?? "nothing")” \(reasons)\n"
                }
            }
            rows += "| \(title) | " + counts.map(String.init).joined(separator: " | ") + " |\n"
        }
        let unmarked = plan.sure.filter { entry in
            guard case .block = entry.place else { return false }
            return !story.marks.contains { $0.place == entry.place && $0.range.overlaps(entry.range) }
        }
        details += unmarked.map { "- Sure, and in no mark: “\($0.old)”\n" }.joined()
        func isKind(_ found: Nearby, _ kind: String) -> Bool { "\(found.kind)".hasPrefix(kind) }
        var missing = 0
        for (kind, words) in story.nearby where !plan.nearby.contains(where: { isKind($0, kind) && !$0.words.isEmpty && ($0.words.contains(words) || words.contains($0.words)) }) {
            missing += 1
            details += "- Nearby, missing: \(kind), “\(words)”\n"
        }
        let extra = plan.nearby.filter { found in
            !story.nearby.contains { isKind(found, $0.kind) && ($0.words.contains(found.words) || found.words.contains($0.words)) }
        }
        details += extra.map { "- Nearby, not marked: \("\($0.kind)".prefix(20)), “\($0.words)”\n" }.joined()
        let table = "### \(name)\n\n\(rows)\nNearby: \(story.nearby.count - missing) of \(story.nearby.count) found, \(extra.count) more listed. Wrong and sure: \(wrong).\n\n\(details)\n"
        print(table)
        if let file = ProcessInfo.processInfo.environment["RENAME_SCORES"] {
            let old = (try? String(contentsOfFile: file, encoding: .utf8)) ?? "# Renaming in the practice stories\n\n"
            try (old + table).write(toFile: file, atomically: true, encoding: .utf8)
        }
        #expect(wrong == 0 && unmarked.isEmpty)
    }
}
