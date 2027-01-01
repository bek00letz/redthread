import PracticeStories
import ProjectModel
import Testing
@testable import StoryMemory

/// Whom a title before a name speaks of. Two titles that can't belong to one person never share a card, in any language.
struct TitleTests {
    private func read(_ chapters: String..., language: LanguageTag = "en", people: [String]) async throws -> StoryRecord {
        let project = try PracticeStory(name: "test", chapters: chapters, language: language).project
        return await MemoryReader(suggester: FakeModel(people: people), finder: nil).read(project).record
    }

    /// The names on every card, as they are written first.
    private func cards(_ record: StoryRecord) -> Set<Set<String>> { Set(record.entities.map { Set($0.names.map(\.text)) }) }

    @Test(arguments: [
        ("en", "Mr. John Vance", "Mrs. John Vance"), ("en", "Mr. Tobin Hale", "Mrs. Tobin Hale"), ("en", "Lord Ives Hale", "Lady Ives Hale"),
        ("en", "Monsieur Luc Aubry", "Madame Luc Aubry"), ("de", "Herr Hans Weber", "Frau Hans Weber"), ("fr", "M. Luc Aubry", "Mme Luc Aubry"),
        ("es", "Señor Juan Vidal", "Señora Juan Vidal"), ("it", "Signor Marco Testa", "Signora Marco Testa"), ("pt", "Senhor João Prado", "Senhora João Prado"),
    ]) func herHusbandsNameIsNotHers(_ language: String, _ his: String, _ hers: String) async throws {
        for text in ["\(his) – \(hers) – \(his)", "\(hers) – \(his) – \(hers)"] {
            let record = try await read(text, language: LanguageTag(name: ExactString(language)), people: [his, hers])
            let one = try #require(record.one(his)), two = try #require(record.one(hers))
            #expect(one.id != two.id && !record.asksAbout(one.id, two.id), "\(text)")
        }
    }

    @Test func herOwnNameIsHers() async throws {
        #expect(cards(try await read("Mrs. Charlotte Vance sat down. Charlotte Vance laughed. Charlotte left.", people: ["Mrs. Charlotte Vance", "Charlotte Vance"]))
            == [["Mrs. Charlotte Vance", "Charlotte Vance", "Charlotte"]])
        // "Miss" goes with nobody else's name, so Tobin is she.
        #expect(cards(try await read("Miss Tobin Hale sat down. Later she was Mrs. Tobin Hale. Tobin Hale laughed.", people: ["Miss Tobin Hale", "Mrs. Tobin Hale", "Tobin Hale"])).count == 1)
    }

    /// Nobody knows whether Tobin is she or her husband. So it is asked, and John is known to be he.
    @Test func aNameWhoseBearerIsNotKnownIsAskedAbout() async throws {
        for text in ["Mrs. Tobin Hale sat down. Tobin Hale laughed.", "Tobin Hale laughed. Mrs. Tobin Hale sat down."] {
            let record = try await read(text, people: ["Mrs. Tobin Hale", "Tobin Hale"])
            let one = try #require(record.one("Mrs. Tobin Hale")), two = try #require(record.one("Tobin Hale"))
            #expect(one.id != two.id && record.asksAbout(one.id, two.id))
        }
        let record = try await read("Mrs. Tobin Hale sat down. Tobin laughed.", people: ["Mrs. Tobin Hale", "Tobin"])
        #expect(record.entities.count == 2 && record.questions.contains { $0.reasons == [.firstName] })
        let known = try await read("John Vance laughed. Mrs. John Vance sat down. John left.", people: ["Mrs. John Vance", "John Vance", "John"])
        #expect(cards(known) == [["John Vance", "John"], ["Mrs. John Vance"]] && known.questions.isEmpty)
    }

    @Test func sirRobertIsNobodyWhoIsMister() async throws {
        #expect(cards(try await read("Mr. Robert Vance sat down. Sir Robert laughed. Robert left.", people: ["Mr. Robert Vance", "Sir Robert", "Robert"]))
            == [["Mr. Robert Vance", "Robert"], ["Sir Robert"]])
        #expect(cards(try await read("Sir Robert Vance sat down. Sir Robert laughed.", people: ["Sir Robert Vance", "Sir Robert"])).count == 1)
    }

    /// A chapter that only names Mrs. Vance doesn't make her the one who is called Vance, and neither does one that has Ilse.
    @Test func aBareNameGoesToNobodyWhoIsNotCalledThat() async throws {
        let people = ["Mr. Vance", "Mrs. Vance", "Ilse Vance", "Ilse", "Vance"]
        for (last, isHers) in [("Mrs. Vance opened the gate. Vance coughed.", false), ("Ilse opened the gate. Vance coughed.", false), ("Ilse Vance opened the gate. Vance coughed.", true)] {
            let record = try await read("Mr. Vance sat down. Mrs. Vance laughed. Ilse Vance left.", last, people: people)
            let found = record.entities.filter { $0.names.contains { $0.text == "Vance" } }
            #expect(found.count == 1 && found[0].names.contains { $0.text == "Ilse Vance" } == isHers, "\(last)")
        }
    }

    /// Whatever a table calls a title is one for whoever joins names, too: "Nurse Hale", and "Fräulein Hale" in a German book.
    @Test func everyTitleCounts() async throws {
        #expect(cards(try await read("Nurse Hale sat down. Hale laughed.", people: ["Nurse Hale", "Hale"])) == [["Nurse Hale", "Hale"]])
        for (language, words) in TitleWords.byLanguage {
            #expect(words.all.isSubset(of: LanguageRules.titles(in: [language + "-XX"])))
            #expect(words.all.isSubset(of: NameLanguage.of(language).titles))
        }
        // In an English book Don is a first name.
        #expect(PersonName("Don Vance")?.first == "don" && PersonName("Don Vance", nameWords: NameWords(in: ["es"]))?.family == "vance")
        #expect(PersonName("Mrs. John Vance") == PersonName("Mrs. John Vance").map { var name = $0; name.first = nil; name.husband = "john"; return name })
        #expect(PersonName("Mrs. Ann Vance")?.first == "ann")
        #expect(LanguageRules.pronoun(ofTitles: ["frau", "doktor"]) == "she" && LanguageRules.pronoun(ofTitle: "doctor") == nil && LanguageRules.pronoun(ofTitle: "mme") == "she")
    }

    // MARK: Words that are not the name

    @Test(arguments: [
        ("en", "Old Mara", "Old", "Mara", ""), ("en", "YOUNG MARA", "YOUNG", "MARA", ""), ("en", "Poor old Mrs. Mara Vance", "Poor old Mrs.", "Mara Vance", ""),
        ("en", "Uncle Tom", "Uncle", "Tom", ""), ("en", "Mara Vance, Jr.", "", "Mara Vance", "Jr."), ("en", "Mara the Elder", "", "Mara", "the Elder"),
        // Somebody is called that as well.
        ("en", "Tom Young", "", "Tom Young", ""), ("en", "Young", "", "Young", ""), ("en", "Mrs. Young", "Mrs.", "Young", ""), ("en", "Mother", "Mother", "", ""),
        ("de", "Die alte Mara", "", "Die alte Mara", ""), ("de", "Alte Mara", "Alte", "Mara", ""), ("de", "Hans der Ältere", "", "Hans", "der Ältere"),
        ("fr", "Petite Mara", "Petite", "Mara", ""), ("en", "Petite Mara", "", "Petite Mara", ""), ("es", "Vieja Mara", "Vieja", "Mara", ""),
        ("it", "Povero Tom", "Povero", "Tom", ""), ("pt", "Velho Tom", "Velho", "Tom", ""),
    ]) func whatIsTheName(_ language: String, _ written: String, _ before: String, _ name: String, _ after: String) {
        let parts = NameParts(written, NameWords(in: [language]))
        #expect(parts.before.joined(separator: " ") == before && parts.text == name && parts.after.joined(separator: " ") == after, "\(parts)")
    }

    @Test func whoeverIsPoorIsNobodyElse() async throws {
        #expect(cards(try await read("Mara sat. Poor Mara sighed. Old Mara slept.", people: ["Mara", "Poor Mara", "Old Mara"])) == [["Mara", "Poor Mara", "Old Mara"]])
    }

    /// The page shows MARA, whatever was typed.
    @Test(arguments: [["Mara", "mara", "mara"], ["mara", "mara", "mara (v.o.)"], ["MARA", "mara", "Mara met tom"]]) func aNameAboveLinesMayBeTypedWithoutCapitals(_ cues: [String]) async throws {
        for form in [FormID.screenplay, .novel] {
            var ids = IdentityMaker(), project = Project(id: ids.make(), form: form)
            let id = try project.addSection(role: ProjectForm.named(form).bodyRoles[0], ids: &ids)
            let blocks = cues.flatMap { [(BlockKind.cue, $0), (.dialogue, "No, never.")] }.map { TextBlock(id: ids.make(), kind: $0.0, text: ExactString($0.1)) }
            try project.setSection(ProjectSection(header: project.sections[id]!.header, scenes: [ProjectScene(id: ids.make(), blocks: blocks)]))
            let record = await MemoryReader(suggester: nil, finder: NameFinder()).read(project).record, mara = try #require(record.one("Mara"))
            #expect(mara.mentions.map(\.passage.quote.string) == cues.map { String($0.prefix(4)) } && record.entities.count == 1)
        }
    }
}
