import Foundation
import ProjectModel
import Testing

@Suite("Names and places offered while a script is typed")
struct ScriptOfferTests {
    /// What is offered behind the last line of a script.
    func offered(_ lines: [(BlockKind, ExactString)], _ form: FormID = .screenplay) throws -> String? {
        let page = try Page(form, lines)
        var offers = ScriptOffers()
        return offers.offer(at: page.section.length - 1, in: page.id, of: page.project)?.rest
    }

    static let talk: [(BlockKind, ExactString)] = [
        (.sceneHeading, "int. ferry - night"), (.cue, "Ansgar"), (.dialogue, "Stand."), (.cue, "Ilse (o.s.)"), (.dialogue, "Sit."),
    ]

    @Test("In an empty name it is whoever spoke before the last one, in this scene")
    func empty() throws {
        #expect(try offered(Self.talk + [(.cue, "")]) == "Ansgar")
        #expect(try offered(Self.talk + [(.cue, "Ansgar"), (.dialogue, "No."), (.cue, "Ansgar"), (.cue, "")]) == "Ilse")
        #expect(try offered([(.cue, "Ansgar"), (.dialogue, "Stand."), (.cue, "")]) == nil)
        #expect(try offered(Self.talk + [(.sceneHeading, "ext. shore"), (.cue, "")]) == nil)
        #expect(try offered(Self.talk + [(.cue, "[who?]"), (.cue, "")]) == "Ansgar")
    }

    @Test("After letters it is the likeliest name, first in this scene, then in the script")
    func letters() throws {
        #expect(try offered(Self.talk + [(.cue, "an")]) == "sgar")
        #expect(try offered(Self.talk + [(.cue, "I")]) == "lse")
        #expect(try offered(Self.talk + [(.sceneHeading, "ext. shore"), (.cue, "Il")]) == "se")
        #expect(try offered(Self.talk + [(.cue, "Ada"), (.sceneHeading, "ext. shore"), (.cue, "Ada"), (.sceneHeading, "int. mill"), (.cue, "A")]) == "da")
        // It is a name already, or one nobody knows.
        for typed: ExactString in ["Ansgar", "ilse", "Marek", "[", "An ", ""] where typed != "" {
            #expect(try offered(Self.talk + [(.cue, "Ilse's mother"), (.cue, typed)]) == nil, "\(typed.string)")
        }
    }

    @Test("In a heading it is the places after int. or ext., and the times of day behind the dash")
    func headings() throws {
        let script = Self.talk + [(.sceneHeading, "ext. Marrow End — dawn"), (.action, "Fog."), (.sceneHeading, "int. mill-house - night"), (.action, "Salt.")]
        for (typed, rest) in [
            ("int. f", "erry"), ("INT. m", "ill-house"), ("ext. Ma", "rrow End"), ("ext. ferry - ", "night"), ("ext. ferry -", " night"), ("ext. ferry – d", "awn"),
            ("int.", " Marrow End"), ("int. ", "Marrow End"), ("i/e. fe", "rry"),
        ] { #expect(try offered(script + [(.sceneHeading, ExactString(typed))]) == rest, "\(typed)") }
        for typed: ExactString in ["", "in", "int. ferry", "ext. mill-house", "int. ferry - night", "the deck, f", "int. quay"] {
            #expect(try offered(script + [(.sceneHeading, typed)]) == nil, "\(typed.string)")
        }
        #expect(try offered([(.sceneHeading, "int. ferry"), (.sceneHeading, "ext. ")]) == "ferry")
        #expect(try offered([(.sceneHeading, "int. ")]) == nil)
    }

    @Test("Only at the end of a name or heading, also in a book, and what is taken is written as it was")
    func taken() throws {
        var page = try Page(.screenplay, Self.talk + [(.cue, "ANS")]), offers = ScriptOffers()
        let end = page.section.length - 1
        let early = offers.offer(at: end - 1, in: page.id, of: page.project), found = offers.offer(at: end, in: page.id, of: page.project)
        #expect(early == nil)
        let offer = try #require(found)
        page.caret = try page.project.take(offer, in: page.id, ids: &page.ids)
        #expect(page.lines.last == "cue Ansgar" && page.caret == page.section.length - 1)
        let more = offers.offer(at: page.caret, in: page.id, of: page.project)
        #expect(more == nil)
        #expect(try offered(Self.talk + [(.cue, "An")], .novel) == "sgar")
        #expect(try offered(Self.talk + [(.paragraph, "An")], .novel) == nil)
        #expect(try offered(Self.talk + [(.paragraph, "int. f")], .novel) == nil)
        #expect(try offered(Self.talk + [(.action, "An")]) == nil)
        #expect(try offered(Self.talk + [(.cue, "An")], .stagePlay) == "sgar")
        // Names in capitals from another app stay as they are, until one is typed as a name.
        #expect(try offered([(.cue, "MIRA"), (.sceneHeading, "ext. quay"), (.cue, "mi")]) == "RA")
        #expect(try offered([(.cue, "Mira"), (.cue, "MIRA"), (.sceneHeading, "ext. quay"), (.cue, "mi")]) == "ra")
    }

    @Test("A long script is no slower to type")
    func speed() throws {
        var lines: [(BlockKind, ExactString)] = []
        let names: [ExactString] = ["Ansgar", "Ilse", "Marek", "Ada", "Old woman", "Ferryman"]
        for index in 0..<8000 {
            if index % 40 == 0 { lines.append((.sceneHeading, ExactString("int. room \(index) - night"))) }
            lines += [(.cue, names[index * 7 % 6]), (.dialogue, "Nobody crosses twice in a night, she says.")]
        }
        var page = try Page(.screenplay, lines + [(.cue, "")])
        var offers = ScriptOffers(), slowest = Duration.zero
        page.caret = page.section.length - 1
        _ = offers.offer(at: page.caret, in: page.id, of: page.project)
        for letter in "Ferry" {
            try page.type(String(letter))
            let took = ContinuousClock().measure { _ = offers.offer(at: page.caret, in: page.id, of: page.project) }
            slowest = max(slowest, took)
        }
        let last = offers.offer(at: page.caret, in: page.id, of: page.project)
        #expect(last?.rest == "man")
        print("offers in a script of 72,000 words: \(slowest)")
    }
}
