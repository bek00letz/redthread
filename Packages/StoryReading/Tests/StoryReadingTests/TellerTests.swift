import Foundation
import InventedText
import PracticeBook
import ProjectModel
import ProjectSession
import Renaming
import StoryCards
import StoryFacts
import StoryMemory
import StoryTime
import Testing
@testable import StoryReading

/// What the author says of who tells a book by "I", and whatever can happen to the chapters it was said of.
@MainActor @Suite(.serialized)
struct TellerTests {
    let desk: Desk
    init() throws { desk = try Desk() }

    private static let rowing = "I took the oars. My hands were cold, and the rope cut me. I rowed until the bells, and nobody saw me."
    private static let waiting = "I waited on the quay. The lamp went out above me. I counted my steps back to the mill."
    private static let sheSaid = "They saw Ilse swim. They saw Tobin row. The rain went on."

    private func open(_ scenes: [[String]]) async throws -> BookReader {
        let model = ReadingModel(names: Told(names: ["Ilse", "Tobin", "Mara", "Signe"].map { .init($0, .person) }), phrases: PracticeSorter(PracticeSuggester()))
        let book = try PracticeBook.book(scenes.enumerated().map { ("No. \($0 + 1)", $1) }, seed: .random(in: 0 ... .max))
        let reader = BookReader(try desk.open(book), model: model, conditions: Weather(), pace: .hurried)
        try await rest(reader)
        return reader
    }

    private func rest(_ reader: BookReader) async throws { try await wait { reader.isAtRest && reader.isCurrent } }
    private func id(_ name: String, _ reader: BookReader) throws -> ItemID { try #require(reader.reading?.record.entities.first { $0.isCalled(name) }, "\(name)").id }
    private func section(_ number: Int, _ reader: BookReader) -> SectionID { reader.session.project.outline.all[number - 1] }

    private func say(_ name: String, _ number: Int, _ reader: BookReader) async throws {
        try reader.keep(teller: .known(try id(name, reader)), of: section(number, reader))
        try await rest(reader)
    }

    private func sayApart(_ number: Int, _ reader: BookReader) async throws {
        try reader.keepApart(section(number, reader))
        try await rest(reader)
    }

    private func change(_ reader: BookReader, _ body: (inout Project, inout IdentityMaker) throws -> Void) async throws {
        try reader.session.change("Change") { project, ids in
            try body(&project, &ids)
            return nil
        }
        try await rest(reader)
    }

    /// Who tells each part: a name, or the number of the chapter somebody without one begins in.
    private func voices(_ reader: BookReader) -> [String] {
        let reading = reader.reading!
        return reading.narration.parts.map { part in
            switch part.voice {
            case .told(.item(let id)): reading.entity(id)?.label ?? ""
            case .told(.narrator(let id)): "\(reading.project.outline.all.firstIndex(of: id)! + 1)"
            case .nobody: "-"
            case .unclear: "?"
            }
        }
    }

    private func undo(_ reader: BookReader) async throws {
        _ = reader.session.undo()
        try await rest(reader)
    }

    // MARK: Saying it

    @Test func thisIsWhoTellsIt() async throws {
        let reader = try await open([[Self.rowing], [Self.sheSaid], [Self.waiting]])
        try await say("Ilse", 1, reader)
        #expect(voices(reader) == ["Ilse", "-", "Ilse"])
        let ilse = Who.item(try id("Ilse", reader))
        #expect(reader.reading!.scenes().map { $0.who.contains(ilse) } == [true, false, true])
        try await say("Tobin", 3, reader)
        #expect(voices(reader) == ["Tobin", "-", "Tobin"] && reader.session.project.decisions.count == 1, "The last word counts")
        try await undo(reader)
        try await undo(reader)
        #expect(voices(reader) == ["1", "-", "1"])
    }

    @Test func somebodyElseTellsThisOne() async throws {
        let reader = try await open([[Self.rowing], [Self.waiting], [Self.waiting], [Self.sheSaid]])
        try await say("Ilse", 1, reader)
        try await sayApart(2, reader)
        #expect(voices(reader) == ["Ilse", "2", "Ilse", "-"])
        try await say("Tobin", 2, reader)
        #expect(voices(reader) == ["Ilse", "Tobin", "Ilse", "-"])
        // That it is somebody else's can be said of the one the others were named by.
        try await sayApart(1, reader)
        #expect(voices(reader) == ["1", "Tobin", "Ilse", "-"])
    }

    /// What the book says by itself counts less, and where she is somebody else nobody is said to tell.
    @Test func theAuthorKnowsBetter() async throws {
        let reader = try await open([["My name is Ilse. \(Self.rowing)"], [Self.sheSaid], [Self.waiting], ["They saw Mara come. Mara gave me the oars. \(Self.waiting)"]])
        #expect(voices(reader) == ["Ilse", "-", "Ilse", "Ilse"])
        try await say("Mara", 1, reader)
        #expect(voices(reader) == ["Mara", "-", "Mara", "4"])
    }

    @Test func aSceneCanBeSaidToo() async throws {
        let reader = try await open([[Self.rowing, Self.waiting, Self.rowing], [Self.sheSaid]]), tobin = try id("Tobin", reader)
        let scene = reader.session.project.sections[section(1, reader)]!.scenes[1].id
        try await change(reader) { project, ids in
            project.addDecision(.toldApart, about: [.scene(scene)], ids: &ids)
            project.addDecision(.toldBy, about: [.scene(scene), .item(tobin)], ids: &ids)
        }
        #expect(voices(reader) == ["1", "Tobin", "1", "-"])
    }

    // MARK: Chapter by chapter

    private func tell(_ name: String?, _ numbers: Int..., in reader: BookReader) async throws {
        try reader.keep(teller: try name.map { .known(try id($0, reader)) }, ofOnly: numbers.map { section($0, reader) })
        try await rest(reader)
    }

    private func choices(_ numbers: Int..., in reader: BookReader) throws -> TellerChoices {
        try #require(TellerChoices(numbers.map { section($0, reader) }, in: reader.reading!, reader.session.project, chapter: title(reader)))
    }

    /// Who has the chapter on their card, by "I" and in the scenes.
    private func scenes(_ name: String, _ reader: BookReader) throws -> [Bool] {
        let who = Who.item(try id(name, reader))
        return reader.reading!.scenes().map { $0.who.contains(who) }
    }

    /// Ilse, Tobin and Mara tell in turn, and Tobin is somebody in what Ilse tells.
    private func inTurn() async throws -> BookReader {
        let reader = try await open([
            ["I had green eyes. \(Self.rowing) They saw Tobin row. Tobin shouted."], ["I had a scar on my cheek. \(Self.waiting)"], ["I had red hair. \(Self.rowing)"],
            [Self.waiting], [Self.sheSaid + " They saw Mara and Signe."],
        ])
        #expect(voices(reader) == ["1", "1", "1", "1", "-"])
        try await tell("Ilse", 1, 4, in: reader)
        try await tell("Tobin", 2, in: reader)
        try await tell("Mara", 3, in: reader)
        return reader
    }

    @Test func threeTellInTurn() async throws {
        let reader = try await inTurn()
        #expect(voices(reader) == ["Ilse", "Tobin", "Mara", "Ilse", "-"])
        func facts(_ name: String) throws -> [String] { reader.reading!.facts(about: try id(name, reader)).map(\.words.quote.string) }
        #expect(try facts("Ilse").contains("green eyes") && facts("Tobin").contains { $0.contains("scar") } && facts("Mara").contains("red hair"))
        #expect(try facts("Ilse").count { $0.contains("hair") || $0.contains("scar") } == 0 && facts("Tobin").count { $0.contains("eyes") || $0.contains("hair") } == 0)
        // Tobin is in the chapter Ilse tells as well, and that stays hers.
        #expect(try scenes("Tobin", reader) == [true, true, false, false, false])
        #expect(try scenes("Ilse", reader) == [true, false, false, true, false])
        #expect(people(reader).filter { $0.line.hasPrefix("Narrator") }.map(\.name).sorted() == ["Ilse", "Mara", "Tobin"])
        // One undo each, whoever it was and however many chapters.
        try await undo(reader)
        #expect(voices(reader) == ["Ilse", "Tobin", "3", "Ilse", "-"])
        try await undo(reader)
        try await undo(reader)
        #expect(voices(reader) == ["1", "1", "1", "1", "-"] && reader.session.project.decisions.isEmpty)
    }

    @Test func anotherAnswerAndNoAnswerAtAll() async throws {
        let reader = try await inTurn()
        try await tell("Signe", 2, in: reader)
        #expect(voices(reader) == ["Ilse", "Signe", "Mara", "Ilse", "-"])
        // Only that one is worked out again, and then it is whoever tells what nobody has said anything of.
        try await tell(nil, 2, in: reader)
        #expect(voices(reader) == ["Ilse", "2", "Mara", "Ilse", "-"])
        try await tell(nil, 1, in: reader)
        #expect(voices(reader) == ["1", "1", "Mara", "Ilse", "-"])
        try await tell(nil, 1, 2, 3, 4, 5, in: reader)
        #expect(voices(reader) == ["1", "1", "1", "1", "-"] && reader.session.project.decisions.isEmpty)
        let before = reader.session.project
        try await tell(nil, 1, in: reader)
        #expect(reader.session.project == before)
    }

    /// The narrator's card says who the narrator is. A chapter says only who tells that chapter.
    @Test func aChapterIsOnlyItself() async throws {
        let reader = try await open([[Self.rowing], [Self.waiting], [Self.rowing], [Self.sheSaid + " They saw Mara."]])
        try await say("Ilse", 1, reader)
        try await tell("Tobin", 1, in: reader)
        #expect(voices(reader) == ["Tobin", "Ilse", "Ilse", "-"], "The others keep what was said of their narrator")
        try await tell("Tobin", 3, in: reader)
        // From the card it is all that he tells, however it was said.
        try await say("Mara", 1, reader)
        #expect(voices(reader) == ["Mara", "Ilse", "Mara", "-"])
        try await sayApart(3, reader)
        #expect(voices(reader) == ["Mara", "Ilse", "3", "-"])
    }

    @Test func aChapterNobodyHasWrittenYet() async throws {
        let reader = try await open([[Self.rowing], [""], ["I took the oars. I rowed."], [Self.sheSaid]]), two = section(2, reader)
        #expect(voices(reader).filter { $0 != "-" } == ["1", "?"])
        try await tell("Tobin", 2, 3, in: reader)
        let teller = reader.reading!.narration.teller(of: two), tobin = Who.item(try id("Tobin", reader))
        #expect(teller.who == tobin && teller.isSaid)
        #expect(try scenes("Tobin", reader) == [false, true, false], "The chapter without text has no scene yet")
        try reader.session.type("I came back.", replacing: 0..<0, in: two)
        try await rest(reader)
        #expect(voices(reader) == ["1", "Tobin", "Tobin", "-"], "From the first “I” on")
        try reader.session.type("", replacing: 0..<12, in: two)
        try await rest(reader)
        #expect(try choices(2, in: reader).people.first?.isChosen == true && reader.lostAnswers.isEmpty)
        try await tell(nil, 2, in: reader)
        #expect(reader.reading!.narration.teller(of: two).who == nil && voices(reader).contains("Tobin"))
    }

    /// The book keeps its narrator when the chapter it was said of is emptied.
    @Test func anEmptiedChapterStillNamesTheNarrator() async throws {
        let reader = try await open([[Self.rowing], [Self.waiting], [Self.sheSaid]])
        try await say("Ilse", 1, reader)
        try reader.session.type("", replacing: 0..<Self.rowing.utf16.count, in: section(1, reader))
        try await rest(reader)
        #expect(voices(reader).contains("Ilse"))
    }

    @Test func somebodyTheBookDoesNotName() async throws {
        let reader = try await open([[Self.rowing], [""], [Self.sheSaid]])
        try reader.keep(teller: .new("Nilla"), ofOnly: [section(2, reader)])
        try await rest(reader)
        #expect(people(reader).contains { $0.name == "Nilla" && $0.line == "Not in the text yet" })
        // The same name again is the same person, and so is one the book has.
        try reader.keep(teller: .new("nilla"), ofOnly: [section(1, reader)])
        try await rest(reader)
        try reader.keep(teller: .new("Tobin"), ofOnly: [section(3, reader)])
        try await rest(reader)
        #expect(people(reader).count { $0.name.lowercased() == "nilla" } == 1 && people(reader).count { $0.name == "Tobin" } == 1)
        #expect(voices(reader).first == "Nilla")
        #expect(throws: AnswerProblem.self) { try reader.keep(teller: .new("  "), ofOnly: [section(1, reader)]) }
        for _ in 0..<3 { try await undo(reader) }
        #expect(!people(reader).contains { $0.name == "Nilla" } && reader.session.project.items.isEmpty)
    }

    @Test func chaptersGoAlongWithWhatIsSaidOfThem() async throws {
        let reader = try await inTurn(), ids = reader.session.project.outline.all
        // Moved.
        try await change(reader) { project, _ in try project.moveSection(ids[2], to: .body, at: 0) }
        #expect(voices(reader) == ["Mara", "Ilse", "Tobin", "Ilse", "-"])
        try await undo(reader)
        // Split.
        try await change(reader) { project, ids in try project.splitSection(project.outline.all[1], at: 26, ids: &ids) }
        #expect(voices(reader).filter { $0 == "Tobin" }.count == 2 && !voices(reader).contains("?"))
        try await undo(reader)
        // Another name, and two who are one.
        try reader.join(try id("Mara", reader), with: try id("Signe", reader))
        try await rest(reader)
        #expect(Set(voices(reader)).count == 4 && !voices(reader).contains("3"))
        try await undo(reader)
        // Deleted: Tobin told nothing else, and Ilse does.
        try await change(reader) { project, _ in try project.deleteSection(ids[0]) }
        #expect(reader.lostAnswers.isEmpty && voices(reader) == ["Tobin", "Mara", "Ilse", "-"])
        try await change(reader) { project, _ in try project.deleteSection(ids[1]) }
        #expect(reader.lostAnswers.map(\.name) == ["Tobin"])
    }

    /// What the menu of a chapter says.
    @Test func whatCanBeChosen() async throws {
        let reader = try await open([[Self.rowing], [""], [Self.sheSaid]])
        #expect(try choices(1, in: reader).line == "Somebody tells it who has no name yet" && choices(1, in: reader).isWorkedOut)
        #expect(try choices(2, in: reader).line == "Nobody says “I” here so far")
        #expect(try choices(2, in: reader).people.map(\.name) == ["Ilse", "Tobin"])
        try await tell("Tobin", 2, in: reader)
        let one = try choices(2, in: reader), both = try choices(1, 2, in: reader)
        #expect(one.line == "You said who tells it" && !one.isWorkedOut && one.people.map(\.name) == ["Tobin", "Ilse"] && one.people.map(\.isChosen) == [true, false])
        #expect(both.line == "Different people tell these" && both.people.first?.isChosen == nil)
        #expect(one.everybody.count == 2)
        try await say("Ilse", 1, reader)
        #expect(try choices(1, in: reader).people.map(\.name) == ["Ilse", "Tobin"])
    }

    @Test func aPartIsItsChaptersAndADedicationIsNobodys() async throws {
        let reader = try await open([[Self.rowing], [Self.waiting], [Self.sheSaid]])
        var part: SectionID?, page: SectionID?
        try await change(reader) { project, ids in
            let chapters = project.outline.all
            part = try project.addSection(role: .part, title: "One", ids: &ids)
            page = try project.addSection(role: .dedication, in: .front, ids: &ids)
            for (index, id) in chapters.prefix(2).enumerated() { try project.moveSection(id, to: .body, inside: part, at: index) }
        }
        let project = reader.session.project
        #expect(BookReading.chapters(in: [part!], of: project).count == 2 && BookReading.chapters(in: [page!], of: project).isEmpty)
        #expect(TellerChoices([page!], in: reader.reading!, project, chapter: title(reader)) == nil)
        // It is offered for all that are selected, or not at all.
        #expect(TellerChoices.sections([part!], of: project)?.count == 2 && TellerChoices.sections([part!, page!], of: project) == nil)
    }

    // MARK: What happens to the chapters

    @Test func itHoldsHoweverTheWordsAreRewritten() async throws {
        let reader = try await open([[Self.rowing], [Self.waiting], [Self.sheSaid]]), one = section(1, reader)
        try await say("Ilse", 1, reader)
        let length = Self.rowing.utf16.count
        try reader.session.type("Nobody took the oars. The rope was cold.", replacing: 0..<length, in: one)
        try await rest(reader)
        #expect(voices(reader) == ["-", "Ilse", "-"] && reader.lostAnswers.isEmpty)
        try reader.session.type(Self.waiting, replacing: 0..<40, in: one)
        try await rest(reader)
        #expect(voices(reader) == ["Ilse", "Ilse", "-"])
    }

    @Test func bothHalvesKeepIt() async throws {
        let reader = try await open([[Self.rowing], ["\(Self.waiting)\n\n\(Self.rowing)"], [Self.sheSaid]]), two = section(2, reader)
        try await say("Ilse", 1, reader)
        try await sayApart(2, reader)
        try await say("Tobin", 2, reader)
        try await change(reader) { project, ids in try project.splitSection(two, at: Self.waiting.utf16.count + 1, ids: &ids) }
        #expect(voices(reader) == ["Ilse", "Tobin", "Tobin", "-"])
        try await undo(reader)
        #expect(voices(reader) == ["Ilse", "Tobin", "-"])
        // In the middle of a scene that was said for itself.
        let scene = reader.session.project.sections[two]!.scenes[0].id
        try await change(reader) { project, ids in
            for decision in project.decisions where decision.places == [.section(two)] { project.removeDecision(decision.id) }
            project.addDecision(.toldApart, about: [.scene(scene)], ids: &ids)
        }
        try await change(reader) { project, ids in try project.splitScene(at: Self.waiting.utf16.count + 1, in: two, ids: &ids) }
        #expect(voices(reader) == ["Ilse", "2", "2", "-"] || voices(reader) == ["Ilse", "2", "-"], "\(voices(reader))")
        #expect(reader.session.project.decisions.last?.places.count == 2)
    }

    /// An empty scene after it is no half of it.
    @Test func whatIsNewIsNotSaidToBeTheirs() async throws {
        let reader = try await open([[Self.rowing], [Self.waiting]])
        try await sayApart(2, reader)
        try await change(reader) { project, ids in try project.addSection(role: .chapter, ids: &ids) }
        #expect(reader.session.project.decisions[0].places == [.section(section(2, reader))])
    }

    @Test func ofTwoThatBecomeOneEachSceneKeepsItsOwn() async throws {
        let reader = try await open([[Self.rowing, Self.waiting], [Self.waiting, Self.rowing], [Self.sheSaid]]), two = section(2, reader)
        try await say("Ilse", 1, reader)
        try await sayApart(2, reader)
        try await say("Tobin", 2, reader)
        try await change(reader) { project, ids in try project.joinSectionToPrevious(two, ids: &ids) }
        #expect(voices(reader) == ["Ilse", "Ilse", "Tobin", "Tobin", "-"] && reader.lostAnswers.isEmpty)
    }

    /// The other way round, nobody has said of the one that was joined who tells it.
    @Test func whatIsJoinedToItIsNotTheirs() async throws {
        let reader = try await open([[Self.waiting], [Self.rowing], [Self.waiting], [Self.sheSaid]]), three = section(3, reader)
        try await sayApart(2, reader)
        try await change(reader) { project, ids in try project.joinSectionToPrevious(three, ids: &ids) }
        #expect(voices(reader) == ["1", "2", "1", "-"])
    }

    @Test func aSceneThatIsPartOfAnotherOneIsShownAsLost() async throws {
        let reader = try await open([[Self.rowing, Self.waiting], [Self.sheSaid]]), scene = reader.session.project.sections[section(1, reader)]!.scenes[1].id
        try await change(reader) { project, ids in project.addDecision(.toldApart, about: [.scene(scene)], ids: &ids) }
        try await change(reader) { project, _ in try project.joinSceneToPrevious(scene) }
        #expect(voices(reader) == ["1", "-"] && reader.lostAnswers.map(\.meaning) == [.otherTeller])
        try await undo(reader)
        #expect(reader.lostAnswers.isEmpty)
    }

    @Test func theBookKeepsItsNarratorWhenTheirFirstChapterGoes() async throws {
        let reader = try await open([[Self.rowing], [Self.waiting], [Self.sheSaid], [Self.waiting]])
        try await say("Ilse", 1, reader)
        try await sayApart(2, reader)
        var gone = section(1, reader)
        try await change(reader) { project, _ in try project.deleteSection(gone) }
        #expect(voices(reader) == ["1", "-", "Ilse"] && reader.lostAnswers.isEmpty)
        try await undo(reader)
        #expect(voices(reader) == ["Ilse", "2", "-", "Ilse"], "One undo for both")
        try await change(reader) { project, _ in try project.deleteSection(gone) }
        gone = section(3, reader)
        try await change(reader) { project, _ in try project.deleteSection(gone) }
        #expect(voices(reader) == ["1", "-"], "Nobody else is taken for her")
        #expect(reader.lostAnswers.map(\.meaning) == [.teller] && reader.lostAnswers.first?.name == "Ilse")
        // It was somebody else's, and now there is nothing of theirs.
        gone = section(1, reader)
        try await change(reader) { project, _ in try project.deleteSection(gone) }
        #expect(reader.lostAnswers.count == 1)
    }

    @Test func movingAChapterChangesNothing() async throws {
        let reader = try await open([[Self.rowing], [Self.waiting], [Self.sheSaid]]), two = section(2, reader)
        try await say("Ilse", 1, reader)
        try await sayApart(2, reader)
        try await change(reader) { project, _ in try project.moveSection(two, to: .body, at: 0) }
        #expect(voices(reader) == ["1", "Ilse", "-"])
    }

    // MARK: What happens to the people

    @Test func itGoesAlongWithANewName() async throws {
        let reader = try await open([[Self.rowing], [Self.sheSaid], [Self.waiting]]), session = reader.session
        try await say("Ilse", 1, reader)
        let before = session.project
        var draft = RenameDraft(try id("Ilse", reader))
        draft.name = "Signe"
        for row in RenameList(draft, after: nil, in: reader.reading!, project: session.project, chapter: { _ in "" }).rows { if case .place(let one) = row { draft.answers[one.id] = .change } }
        let list = RenameList(draft, after: nil, in: reader.reading!, project: session.project) { _ in "" }
        // "I" is no name of hers, so it is in nobody's reach.
        #expect(!reader.reading!.record.entities.contains { entity in entity.isCalled("I") || entity.mentions.contains { $0.passage.quote.string == "I" } })
        try await session.rename(list, undoName: "Rename", keeping: "Before")
        try await rest(reader)
        let text = session.project.sections[section(1, reader)]!.plainText.trimmingCharacters(in: .newlines)
        #expect(text == Self.rowing && session.project.decisions.first { $0.kind == .toldBy }?.names == ["Signe"])
        try await wait { reader.reading!.record.entities.contains { $0.label == "Signe" } }
        #expect(voices(reader) == ["Signe", "-", "Signe"])
        try await undo(reader)
        #expect(session.project.decisions == before.decisions && voices(reader) == ["Ilse", "-", "Ilse"])
    }

    @Test func itGoesAlongWhenTwoAreOneAndBack() async throws {
        let reader = try await open([[Self.rowing], [Self.sheSaid + " They saw Mara row."], [Self.waiting]])
        try await say("Ilse", 1, reader)
        try reader.join(try id("Ilse", reader), with: try id("Mara", reader))
        try await rest(reader)
        #expect(voices(reader) == ["Mara", "-", "Mara"])
        try await undo(reader)
        #expect(voices(reader) == ["Ilse", "-", "Ilse"])
    }

    @Test func itGoesAlongWhenOneIsTwoAndBack() async throws {
        let reader = try await open([[Self.rowing], ["They saw Tobin row. The rain went on. They saw Tobin swim. Nobody called Tobin back."], [Self.waiting]])
        try await say("Tobin", 1, reader)
        let first = try id("Tobin", reader)
        var separation = try #require(reader.separation(of: first))
        separation.say(0, at: [0])
        separation.say(1, at: Array(1..<separation.places.count))
        let people = try reader.keep(separation)
        try await rest(reader)
        #expect(reader.reading!.narration.tellers.map(\.who) == [.item(first)] && people.contains(first))
        // Whoever is new may be the one who tells it, and then they are one again.
        try reader.keep(teller: .known(try #require(people.first { $0 != first })), of: section(1, reader))
        try await rest(reader)
        #expect(reader.reading!.narration.tellers.map(\.who) == [.item(people.first { $0 != first }!)])
        try reader.join(first, with: people.first { $0 != first }!)
        try await rest(reader)
        #expect(voices(reader) == ["Tobin", "-", "Tobin"] && reader.lostAnswers.isEmpty)
    }

    // MARK: Older versions

    @Test func itIsThereInAnOlderVersionToo() async throws {
        let reader = try await open([[Self.rowing], [Self.waiting], [Self.sheSaid]]), session = reader.session
        _ = try await session.saveVersion(named: "First")
        let first = try #require(await session.versions().versions.first { $0.version.name == "First" })
        try await say("Ilse", 1, reader)
        try await sayApart(2, reader)
        try reader.session.type(Self.waiting + " ", replacing: 0..<0, in: section(1, reader))
        _ = try await session.restore(session.contents(of: first.version), undoName: "Back", keeping: "Before")
        try await rest(reader)
        #expect(voices(reader) == ["Ilse", "2", "-"])
        #expect(session.project.sections[section(1, reader)]!.plainText.trimmingCharacters(in: .newlines) == Self.rowing)
    }

    /// In the old version she isn't there at all. What was said of her isn't lost in silence.
    @Test func whoeverIsNotInTheOlderVersionIsShownAsLost() async throws {
        let reader = try await open([[Self.rowing], [Self.waiting], ["The rain went on."]]), session = reader.session
        _ = try await session.saveVersion(named: "First")
        let first = try #require(await session.versions().versions.first { $0.version.name == "First" })
        try reader.session.type(Self.sheSaid + " ", replacing: 0..<0, in: section(3, reader))
        try await rest(reader)
        try await say("Ilse", 1, reader)
        _ = try await session.restore(session.contents(of: first.version), undoName: "Back", keeping: "Before")
        try await rest(reader)
        #expect(voices(reader) == ["1", "1", "-"] && reader.lostAnswers.map(\.meaning) == [.teller])
        try await undo(reader)
        #expect(voices(reader) == ["Ilse", "Ilse", "-"] && reader.lostAnswers.isEmpty)
    }

    // MARK: On the card

    private func card(_ who: Who, _ reader: BookReader, at point: Int? = nil) throws -> StoryCard {
        try #require(StoryCard(of: who, in: reader.reading!, questions: [], lost: reader.lostAnswers, at: point.map { section($0, reader) }, follow: reader.place, chapter: title(reader)))
    }

    private func title(_ reader: BookReader) -> (SectionID) -> String { { id in reader.session.project.outline.all.firstIndex(of: id).map { "Chapter \($0 + 1)" } ?? "" } }

    private func people(_ reader: BookReader) -> [CastList.Entry] {
        CastList(reader.reading, ReadingWords(reader.reading, nil, isPaused: false) { _ in "" }, chapter: title(reader)).rows.compactMap(\.entry)
    }

    @Test func theNarratorHasACardBeforeAnybodyKnowsWhoItIs() async throws {
        let reader = try await open([["I had green eyes. \(Self.rowing)"], [Self.sheSaid], ["I had a scar on my cheek. \(Self.waiting)"]])
        let first = try #require(people(reader).first), card = try card(first.id, reader, at: 3)
        #expect(first.name == "The narrator" && first.line == "Tells 2 chapters, from Chapter 1")
        #expect(card.name == "The narrator" && card.line == "Person · Tells 2 chapters, from Chapter 1" && card.item == nil && card.kinds.isEmpty)
        let words = card.rows.compactMap { if case .words(let words) = $0 { words } else { nil } }
        #expect(words.map(\.text).filter { $0.contains("eyes") || $0.contains("scar") } == ["green eyes", "a scar on my cheek"])
        #expect(words.allSatisfy { $0.corrections.map(\.title) == ["This was misread"] && $0.kinds.isEmpty })
        #expect(card.corrections.map(\.title) == ["This is…", "Somebody else tells Chapter 3"])
        #expect(try self.card(first.id, reader, at: 2).corrections.map(\.title) == ["This is…"], "That chapter isn’t theirs")
    }

    /// The card that was open is hers from then on, with everything the narrator said of herself.
    @Test func theCardIsTheirsOnceTheyHaveAName() async throws {
        let reader = try await open([["I had green eyes. \(Self.rowing)"], [Self.sheSaid], [Self.waiting]]), narrator = try #require(people(reader).first).id
        #expect(reader.reading!.mayTell(section(1, reader), chapter: title(reader)).map(\.name) == ["Ilse", "Tobin"])
        #expect(reader.reading!.teller(narrator, .item(try id("Tobin", reader)))?.section == section(1, reader), "Dropped on each other")
        try await say("Ilse", 1, reader)
        let card = try card(narrator, reader, at: 3), entry = try #require(people(reader).first { $0.name == "Ilse" })
        #expect(card.name == "Ilse" && card.line == "Person · Tells 2 chapters, from Chapter 1" && people(reader).count == 2)
        #expect(entry.line == "Narrator · First in Chapter 2")
        #expect(card.rows.contains { if case .words(let words) = $0 { words.text == "green eyes" && words.corrections.map(\.title).first == "Not about Ilse" } else { false } })
        #expect(card.corrections.map(\.title).suffix(2) == ["Somebody else is the narrator…", "Somebody else tells Chapter 3"])
        try await sayApart(3, reader)
        #expect(people(reader).map(\.line) == ["Tells Chapter 3", "Narrator · First in Chapter 2", "First in Chapter 2"])
        #expect(try self.card(.narrator(section(3, reader)), reader, at: 3).corrections.map(\.title) == ["This is…"])
    }

    /// The book the window tests use, read without a model as they do.
    @Test func theInventedBookHasANarrator() async throws {
        let reader = BookReader(try desk.open(try InventedText.castWithNarrator()), nil)
        try await rest(reader)
        let entry = try #require(people(reader).first), card = try card(entry.id, reader)
        #expect(entry.name == "The narrator" && entry.line == "Tells 2 chapters, from Chapter 4")
        #expect(card.rows.contains { if case .words(let words) = $0 { words.text == "green eyes" } else { false } })
        #expect(reader.reading!.teller(.item(try id("Merrow", reader)), entry.id)?.section == section(4, reader))
    }

    /// What the window test for the scenes on a card clicks on.
    @Test func theInventedBookCanBeFollowed() async throws {
        let reader = BookReader(try desk.open(try InventedText.cast()), nil)
        try await rest(reader)
        let card = try card(.item(id("Ilse Brandt", reader)), reader)
        #expect(card.scenes.map(\.text) == ["Ilse Brandt kept the lamp at Larkhouse.", "In the morning Ilse walked down to Vell.", "Ilse hung the blue coat on the hook and said nothing."])
    }

    /// Nobody in the book has a name, so it can only be somebody new.
    @Test func whoeverIsAloneCanBeNamedToo() async throws {
        let reader = try await open([[Self.rowing], [Self.waiting]]), entry = try #require(people(reader).first)
        #expect(entry.line == "Tells the whole book" && reader.reading!.sectionToName(entry.id) == section(1, reader))
        #expect(try card(entry.id, reader, at: 2).corrections.map(\.title) == ["This is…", "Somebody else tells Chapter 2"])
        try reader.keep(teller: .new(" Nilla "), of: section(1, reader))
        try await rest(reader)
        #expect(people(reader).map(\.name) == ["Nilla"] && people(reader)[0].line == "Narrator · Not in the text yet")
        #expect(voices(reader) == ["Nilla", "Nilla"])
    }

    @Test func aBookToldByHerHasNoNarrator() async throws {
        let reader = try await open([[Self.sheSaid]])
        #expect(people(reader).map(\.name) == ["Ilse", "Tobin"])
        #expect(StoryCard(of: .narrator(section(1, reader)), in: reader.reading!, questions: [], follow: reader.place) { _ in "" } == nil)
    }

    @Test func whatWasSaidOfAChapterThatIsGoneCanBeLetGo() async throws {
        let reader = try await open([[Self.rowing], [Self.sheSaid]]), one = section(1, reader)
        try await say("Ilse", 1, reader)
        try await change(reader) { project, _ in try project.deleteSection(one) }
        let lost = try #require(card(.item(id("Ilse", reader)), reader).rows.compactMap { if case .lost(let words) = $0 { words } else { nil } }.first)
        #expect(lost.text == "Ilse" && lost.line == "You said they tell a chapter that is gone" && !lost.answer.canMove)
        try reader.forget(lost.id)
        try await rest(reader)
        #expect(reader.lostAnswers.isEmpty)
    }
}
