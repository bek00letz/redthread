import ProjectModel
import StoryMemory
import Testing
@testable import StoryFacts

/// Who is what to whom, as the rules read it.
struct TieTests {
    /// "Tobin parent Mara: her father Tobin", and a question mark for what is only asked.
    private func ties(_ chapters: String...) async throws -> [String] {
        let desk = try await Desk(chapters.joined(separator: "\n")), reading = await desk.read()
        return Self.gist(desk, reading)
    }

    static func gist(_ desk: Desk, _ reading: FactReading) -> [String] {
        func name(_ id: ItemID) -> String { desk.record.entity(id)?.label ?? "?" }
        return reading.ties.map { tie in
            "\(name(tie.one)) \(tie.word ?? tie.relation.name.string) \(name(tie.two))\(tie.isShown ? "" : "?"): \(tie.quotes.map(\.quote.string).joined(separator: " + "))"
        }
    }

    private static let people = "Mara opened the gate. Mara had no lamp.\nTom lit his pipe. Tom coughed.\n"

    @Test(arguments: [
        ("Mara’s father, Tom, was late.", "Tom parent Mara: Mara’s father, Tom"),
        ("Tom’s daughter Mara was late.", "Tom parent Mara: Tom’s daughter Mara"),
        ("Tom, Mara’s uncle, was late.", "Tom uncle Mara: Mara’s uncle"),
        ("Tom was Mara’s brother-in-law.", "Tom brother-in-law Mara: Mara’s brother-in-law"),
        ("Mara was married to Tom.", "Mara married Tom: married to Tom"),
        ("Mara was the sister of Tom.", "Mara siblings Tom: the sister of Tom"),
        ("Mara and Tom were cousins.", "Mara cousin Tom: Mara and Tom were cousins"),
    ]) func theBookSaysItInOnePlace(_ sentence: String, _ tie: String) async throws {
        #expect(try await ties(Self.people + sentence) == [tie])
    }

    /// Which brother he is changes nothing.
    @Test(arguments: ["elder", "only", "tall", "twin", "late", "second", "younger and only"]) func whichOneItIsStaysPlain(_ which: String) async throws {
        let found = try await ties(Self.people + "Mara’s \(which) brother Tom was late.")
        #expect(found == ["Tom siblings Mara: Mara’s \(which) brother Tom"])
    }

    /// Whoever is called that may be a friend, a neighbour or an in-law, and whoever says it may be wrong.
    @Test(arguments: [
        "Mara’s dear brother Tom was late.", "Mara’s beloved and only brother Tom was late.", "Mara’s poor brother Tom was late.",
        "“Mara’s brother Tom is late,” said Greta.", "“Tom is Mara’s brother,” said Greta.", "Greta believed that Tom was Mara’s brother.",
        "\n> Mara’s brother Tom is late. Greta",
    ]) func whatIsOnlySaidIsAskedAndNotShown(_ words: String) async throws {
        let found = try await ties(Self.people + words)
        #expect(found.count == 1 && found.allSatisfy { $0.hasPrefix("Tom siblings Mara?: ") }, "\(found)")
    }

    /// Once the story says it plainly, it is shown with every place.
    @Test func theStorysOwnWordMakesItCertain() async throws {
        let found = try await ties(Self.people + "“Mara’s brother Tom is late,” said Greta.\nTom was Mara’s brother.")
        #expect(found == ["Tom siblings Mara: Mara’s brother Tom + Mara’s brother"])
        // And so does the author, of those very words.
        let desk = try await Desk(Self.people + "Mara’s dear brother Tom was late."), words = desk.words("Mara’s dear brother Tom")
        #expect(Self.gist(desk, await desk.read(nil, [.fact(words, of: desk.id("Mara"), .ties)])) == ["Tom siblings Mara: Mara’s dear brother Tom"])
    }

    /// "Her" is only somebody's if it can't be anybody else's.
    @Test func whoseItIsHasToBeCertain() async throws {
        #expect(try await ties("Mara waited. Her brother Tom was late.") == ["Tom siblings Mara: Her brother Tom"])
        let desk = try await Desk(Self.people + "Mara waited. Her brother Tom was late.")
        #expect(await desk.read().ties.isEmpty)
        #expect(Self.gist(desk, await desk.read(nil, [.fact(desk.words("Her brother Tom"), of: desk.id("Mara"), .ties)])) == ["Tom siblings Mara: Her brother Tom"])
    }

    @Test(arguments: [
        "Mara and Tom were nieces.", "Mara was married to Tom’s brother.", "Was Mara the sister of Tom?",
        "Tom was not Mara’s brother.", "Mara’s brother was late.", "If Tom were Mara’s brother, she would know.",
    ]) func whatItDoesntSayIsNoTie(_ sentence: String) async throws {
        #expect(try await ties(Self.people + sentence).isEmpty)
    }

    @Test func theSameFromTwoPlacesIsOneWithTwoQuotes() async throws {
        let found = try await ties(Self.people + "Mara’s brother Tom was late.\nTom’s sister Mara was not.")
        #expect(found == ["Tom siblings Mara: Mara’s brother Tom + Tom’s sister Mara"])
    }

    /// Nobody settles that but the author.
    @Test func aContradictionIsKeptAndAskedAbout() async throws {
        let desk = try await Desk(Self.people + "Mara’s brother Tom was late.\nMara’s cousin Tom was not.")
        let reading = await desk.read()
        #expect(Self.gist(desk, reading) == ["Tom siblings Mara: Mara’s brother Tom", "Tom cousin Mara: Mara’s cousin Tom"])
        let pair = try #require(reading.pairs.first)
        #expect(reading.pairs.count == 1 && pair.first.words.quote == "Mara’s brother Tom" && pair.second.words.quote == "Mara’s cousin Tom")
        #expect(await desk.read(nil, [.bothRight(pair.first.words, pair.second.words)]).pairs.isEmpty)
    }

    @Test func whatIsNotAboutThemTiesNobody() async throws {
        let desk = try await Desk(Self.people + "Mara’s brother Tom was late."), words = desk.words("Mara’s brother Tom")
        for answer in [FactAnswer.notAFact(words), .notAbout(words, desk.id("Mara")), .notAbout(words, desk.id("Tom"))] {
            #expect(await desk.read(nil, [answer]).ties.isEmpty)
        }
        #expect(await desk.read(nil, [.fact(words, of: desk.id("Mara"), .ties)]).ties.count == 1)
    }

    @Test func aWordForItIsOneOfTheListOrTheBooksOwn() {
        #expect(TieWord("Mother")?.relation == .parent && TieWord("daughter")?.isOfSecond == true)
        #expect(TieWord(" works  for ")?.relation == .worksFor && TieWord("mother-in-law")?.relation == .family)
        #expect(TieWord("godfather")?.relation == "godfather" && TieWord("godfather")?.isListed == false)
        #expect(TieWord("") == nil && TieWord("…") == nil && TieWord("somebody whom she had known for years") == nil)
        // What is in a file is read back as it was meant.
        for relation in [Relation.married, .engaged, .parent, .siblings, .family, .friends, .worksFor, .enemies, "godfather"] {
            #expect(TieWord(relation.name.string)?.relation == relation && TieWord(relation.name.string)?.isOfSecond == false)
        }
    }
}
