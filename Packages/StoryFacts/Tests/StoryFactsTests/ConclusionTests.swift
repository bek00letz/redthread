import ProjectModel
import StoryFacts
import StoryMemory
import Testing

/// What somebody else who read the book concludes from its words.
struct ConclusionTests {
    private let boots = "In the shop Mara took her boots from the rack for children.", bed = "Mara hung her feet over the end of every bed in the mill."
    private func short(_ text: String = "short") -> Conclusion { Conclusion(text)! }

    private func read(_ desk: Desk, _ read: ReadFacts, _ answers: [FactAnswer] = []) async -> FactReading {
        await FactReader(sorter: nil).read(desk.text.project, record: desk.record, read: read, answers: answers)
    }

    private func said(_ reading: FactReading) -> [String] { reading.facts.map { $0.conclusion?.text ?? "“\($0.words.quote)”" } }

    @Test func aConclusionStandsBesideTheWordsItRestsOn() async throws {
        let desk = try await Desk(boots + " Mara had green eyes."), mara = desk.id("Mara"), plain = await desk.read()
        let words = desk.words("her boots from the rack for children")
        let reading = await read(desk, ReadFacts([.init(about: mara, .looks, words, short())]))
        let fact = try #require(reading.facts.first { $0.conclusion != nil })
        #expect(fact.conclusion == short("Short.") && fact.words == words && fact.sentence.quote.string == boots && fact.saying == .told)
        #expect(fact.judgement.certainty == .likely)
        #expect(reading.facts.filter { $0.conclusion == nil } == plain.facts, "the author's own words are what they were")
    }

    @Test func nothingIsTakenOnTrust() async throws {
        let desk = try await Desk(boots + " Perhaps Mara was afraid of the mill. Tom slept."), mara = desk.id("Mara")
        var changed = desk.words("the rack for children"), elsewhere = changed
        changed.quote = "the rack for sailors"
        elsewhere.block = BlockID(desk.id("Tom").uuid)
        let good = ReadFacts.One(about: mara, .looks, desk.words("the rack for children"), short())
        func with(_ change: (inout ReadFacts.One) -> Void) -> ReadFacts.One {
            var one = good
            change(&one)
            return one
        }
        let bad = [
            with { $0.words = changed }, with { $0.words = elsewhere }, with { $0.words.quote = "" }, with { $0.kind = .smell },
            with { $0.about = ItemID(changed.block.uuid) },
            // Not told as so.
            with { $0.words = desk.words("afraid of the mill") },
        ]
        #expect(await said(read(desk, ReadFacts(bad))) == said(desk.read()))
        #expect(await said(read(desk, ReadFacts(bad + [good, good]))).filter { $0 == "short" } == ["short"], "once")
        #expect(Conclusion(" . ") == nil)
        // A conclusion that repeats the words is none.
        let repeated = await read(desk, ReadFacts([with { $0.conclusion = short("The rack for children.") }]))
        #expect(repeated.facts.contains { $0.words.quote == "the rack for children" && $0.conclusion == nil })
    }

    @Test func twoFromOneSentenceAreTwoAndOneFromTwoSentencesIsOne() async throws {
        let desk = try await Desk(boots, "Tom slept. Mara stood on a crate to see out. “Mara needs a ladder for everything,” said Tom."), mara = desk.id("Mara")
        let top = desk.words("from the rack for children"), crate = desk.words("stood on a crate"), ladder = desk.words("needs a ladder")
        let reading = await read(desk, ReadFacts([
            .init(about: mara, .body, crate, short("Short")), .init(about: mara, .looks, top, short()), .init(about: mara, .habits, top, short("careful with money")),
            .init(about: mara, .looks, ladder, short()),
        ]))
        let concluded = reading.facts.filter { $0.conclusion != nil }
        #expect(concluded.count == 3 && Set(concluded.map(\.id)).count == 3)
        #expect(concluded.filter { $0.words == top }.map { $0.conclusion!.text } == ["short", "careful with money"])
        let row = try #require(concluded.first { $0.conclusion == short() })
        // The first place is where it stands, also when it was put under something else there.
        #expect(row.words == top && row.alsoAt == [crate] && row.kind == .looks)
        // What Tom says is what Tom says.
        #expect(concluded.contains { $0.words == ladder && $0.saying == .said(by: .item(desk.id("Tom"))) })
    }

    @Test func anAnswerIsAboutTheConclusionAndNothingElseFromTheWords() async throws {
        let desk = try await Desk("Mara had green eyes. " + boots), mara = desk.id("Mara")
        let eyes = desk.words("green eyes")
        let all = ReadFacts([.init(about: mara, .habits, eyes, short("envious")), .init(about: mara, .looks, eyes, short("not from here"))])
        #expect(await said(read(desk, all)) == ["“green eyes”", "envious", "not from here"])
        #expect(await said(read(desk, all, [.notAFact(eyes, short("envious"))])) == ["“green eyes”", "not from here"])
        #expect(await said(read(desk, all, [.notAbout(eyes, mara, short("envious"))])) == ["“green eyes”", "not from here"])
        // Yes, and it belongs elsewhere.
        let kept = await read(desk, all, [.fact(eyes, of: mara, .origin, short("not from here"))])
        #expect(Set(said(kept)) == ["“green eyes”", "envious", "not from here"])
        #expect(kept.facts.first { $0.conclusion == short("not from here") }.map { $0.judgement == .author && $0.kind == .origin } == true)
        // It stands without anybody who concludes it.
        #expect(await said(read(desk, ReadFacts(), [.fact(eyes, of: mara, .origin, short("not from here"))])).contains("not from here"))
        // What was said about the words themselves means what it always did, and then nothing follows from them.
        #expect(await said(read(desk, all, [.notAFact(eyes)])).isEmpty)
        #expect(await said(read(desk, all, [.fact(eyes, of: mara, .body)])).count == 3)
        let more = ReadFacts([.init(about: mara, .looks, desk.words("had green eyes"), short("a stranger"))])
        #expect(await said(read(desk, more, [.notAFact(eyes)])) == ["a stranger"], "that rests on more")
    }

    @Test func conclusionsAreCompared() async throws {
        let desk = try await Desk("Mara had green eyes.", "Mara looked up, and Tom thought of chestnuts in the rain. Mara laughed."), mara = desk.id("Mara")
        let chestnuts = desk.words("chestnuts in the rain")
        #expect(await read(desk, ReadFacts([.init(about: mara, .looks, desk.words("laughed"), short("brown eyes"))])).pairs.map { [$0.first.words.quote, $0.second.words.quote] } == [["green eyes", "laughed"]])
        #expect(await read(desk, ReadFacts([.init(about: mara, .looks, desk.words("laughed"), short("hazel eyes"))])).pairs.isEmpty)
        // What somebody only thought is no proof.
        #expect(await read(desk, ReadFacts([.init(about: mara, .looks, chestnuts, short("brown eyes"))])).pairs.isEmpty)
    }

    @Test func aPairFromOutsideIsCheckedLikeEverythingElse() async throws {
        let desk = try await Desk(boots, bed + " “Mara is a giant,” said Tom. “Mara is tiny,” said Mara.", "Mara stood on a crate."), mara = desk.id("Mara"), tom = desk.id("Tom")
        let low = ReadFacts.One(about: mara, .looks, desk.words("from the rack for children"), short()), tall = short("tall")
        let high = ReadFacts.One(about: mara, .looks, desk.words("hung her feet over the end of every bed"), tall)
        // Given the wrong way round.
        let pair = try #require(await read(desk, ReadFacts(pairs: [.init(high, low)])).pairs.first)
        #expect(pair.first.conclusion == short() && pair.second.conclusion == tall && pair.second.sentence.quote.string == bed)

        var gone = high, his = high
        gone.words.quote = "hung her feet over the end of no bed"
        his.about = tom
        let giant = ReadFacts.One(about: mara, .looks, desk.words("is a giant"), tall), tiny = ReadFacts.One(about: mara, .looks, desk.words("is tiny"), short())
        let bad: [ReadFacts.Two] = [.init(low, gone), .init(low, his), .init(giant, tiny), .init(low, giant), .init(low, low)]
        #expect(await read(desk, ReadFacts(pairs: bad)).pairs.isEmpty)

        // The same claim from another sentence is the same question.
        let crate = ReadFacts.One(about: mara, .looks, desk.words("stood on a crate"), short()), both = ReadFacts(pairs: [.init(low, high), .init(crate, high)])
        #expect(await read(desk, both).pairs.count == 1)
        #expect(await read(desk, both, [.bothRight(high.words, low.words, tall, short())]).pairs.isEmpty)
        #expect(await read(desk, both, [.bothRight(high.words, low.words)]).pairs.count == 1, "that was about the words")
        #expect(await read(desk, both, [.notAFact(high.words, tall)]).pairs.isEmpty)
    }
}
