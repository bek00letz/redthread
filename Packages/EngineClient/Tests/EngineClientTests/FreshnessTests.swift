import Foundation
import Testing

@testable import EngineClient

struct FreshnessTests {
    /// One person mentioned in two blocks, one fact in the first, and one
    /// warning that rests on both.
    private func analysis() -> Analysis {
        let first = span("b0", 0, "Ruth")
        let second = span("b1", 5, "Ruth")
        return Analysis(
            projectID: "project", scopeID: "scope", revision: 1,
            people: [
                .init(
                    id: "e", kind: "person", name: "Ruth", aliases: [], titles: [], status: "accepted", confidence: 1,
                    mentions: [first, second])
            ],
            places: [], others: [], unresolved: [],
            facts: [.init(id: "f", kind: "presence.enter", subjects: ["Ruth"], confidence: 1, spans: [first])],
            dialogue: [], events: [], eventsTruncated: false,
            warnings: [
                .init(
                    id: "w", kind: "age-conflict", category: "facts", severity: "review", people: ["Ruth"],
                    confidence: 1, spans: [first, second])
            ],
            skipped: [])
    }

    @Test func nothingIsLostWhileTheTextStands() {
        #expect(analysis().current(in: snapshot("Ruth came in.", "Then Ruth left.")) == analysis())
    }

    @Test func editingABlockDropsOnlyWhatRestedOnIt() {
        let result = analysis().current(in: snapshot(revision: 2, "Oh, Ruth came in.", "Then Ruth left."))
        #expect(result.revision == 2)
        #expect(result.people.first?.mentions == [span("b1", 5, "Ruth")])
        #expect(result.facts.isEmpty)
        #expect(result.warnings.isEmpty)
    }

    @Test func aPersonWithNoMentionsLeftIsDropped() {
        #expect(analysis().current(in: snapshot("Someone came in.", "Then she left.")).people.isEmpty)
    }

    @Test func aNameNobodyOwnsYetFollowsTheSameRule() {
        var one = analysis()
        one.unresolved = [.init(name: "Webb", mentions: [span("b0", 0, "Webb"), span("b1", 5, "Webb")])]
        let result = one.current(in: snapshot("Webb came in.", "Then someone left."))
        #expect(result.unresolved == [.init(name: "Webb", mentions: [span("b0", 0, "Webb")])])
    }

    @Test func aDeletedBlockTakesItsFindingsWithIt() {
        let result = analysis().current(in: snapshot("Ruth came in."))
        #expect(result.people.first?.mentions == [span("b0", 0, "Ruth")])
        #expect(result.warnings.isEmpty)
    }

    /// Swift calls these two spellings equal; a position must not.
    @Test func theTwoFormsOfAnAccentAreDifferentText() {
        var one = analysis()
        one.people[0].mentions = [span("b0", 0, "Zo\u{EB}")]
        #expect(one.current(in: snapshot("Zo\u{EB} came in.")).people.count == 1)
        #expect(one.current(in: snapshot("Zoe\u{308} came in.")).people.isEmpty)
    }

    @Test(arguments: [(-1, 4), (0, 0), (0, 99), (99, 4), (Int.max, Int.max), (0, Int.max), (0, Int.min)])
    func impossiblePositionsAreDropped(start: Int, length: Int) {
        var one = analysis()
        one.people[0].mentions[0].start16 = start
        one.people[0].mentions[0].length16 = length
        #expect(one.current(in: snapshot("Ruth came in.")).people.isEmpty)
    }
}
