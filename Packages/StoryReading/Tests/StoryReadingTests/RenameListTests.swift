import Foundation
import InventedText
import ProjectFile
import ProjectModel
import ProjectSession
import Renaming
import StoryMemory
import Testing
@testable import StoryCards
@testable import StoryReading

/// Another name everywhere: what the list asks, what it says, and what the change does.
@MainActor @Suite(.serialized)
struct RenameListTests {
    let desk: Desk
    init() throws { desk = try Desk() }

    /// The invented book, with paragraphs added to its last chapter.
    private func open(_ more: [(kind: BlockKind, text: String)] = []) async throws -> (session: ProjectSession, reader: BookReader) {
        var project = try InventedText.cast(), ids = IdentityMaker()
        let last = try #require(project.outline.sections(in: .body).last), old = try #require(project.sections[last])
        var scenes = old.scenes, scene = scenes.removeLast()
        scene = ProjectScene(header: scene.header, blocks: scene.blocks + more.map { TextBlock(header: BlockHeader(id: ids.make(), kind: $0.kind), inlines: [.text(ExactString($0.text), Marks())]) })
        scenes.append(scene)
        try project.setSection(ProjectSection(header: old.header, scenes: scenes))
        let session = try desk.open(project), reader = BookReader(session, nil)
        try await wait { reader.isAtRest }
        return (session, reader)
    }

    private func draft(_ old: String, _ new: String, _ reader: BookReader) throws -> RenameDraft {
        var draft = RenameDraft(try #require(reader.reading?.record.entities.first { $0.names.contains { $0.text == old } }).id)
        draft.name = new
        return draft
    }

    private func list(_ draft: RenameDraft, _ session: ProjectSession, _ reader: BookReader) -> RenameList {
        RenameList(draft, after: nil, in: reader.reading!, project: session.project) { session.project.sections[$0]?.title.string ?? "" }
    }

    private func text(_ project: Project) -> String { project.outline.all.compactMap { project.sections[$0] }.flatMap(\.blocks).map(\.plainText).joined(separator: "\n") }

    private func places(_ list: RenameList, _ group: RenameDraft.Group) -> [RenameList.Place] {
        list.rows.compactMap { if case .place(let one) = $0, one.group == group { one } else { nil } }
    }

    private func question(_ list: RenameList) -> RenameList.Everyone? { list.rows.lazy.compactMap { if case .everyone(let one) = $0 { one } else { nil } }.first }

    @Test func oneQuestionStandsForAllItSettles() async throws {
        let (session, reader) = try await open([("paragraph", "“Another Ilse,” said Tobin.")])
        var draft = try draft("Ilse Brandt", "Vera Lind", reader), list = list(draft, session, reader)
        let asked = try #require(question(list))
        #expect(asked.question == "Is “Ilse” always Ilse Brandt?" && asked.places == "5 places")
        // The whole name is sure, and only what has a reason of its own is below the question.
        #expect(list.count == 1 && list.canChange && list.button == "Change everywhere")
        #expect(places(list, .look).map(\.reason) == ["Probably Ilse Brandt", "May be somebody else"])
        #expect(list.remark == "7 places wait for you. Until then they stay as they are.")

        draft.everyone["Ilse"] = true
        list = self.list(draft, session, reader)
        #expect(question(list) == nil && list.count == 6 && list.open == 2)
        #expect(places(list, .look).map(\.reason) == ["Probably Ilse Brandt", "May be somebody else"])

        draft.everyone["Ilse"] = false
        list = self.list(draft, session, reader)
        #expect(question(list) == nil && list.count == 1 && places(list, .look).count == 7)
        await session.close()
    }

    private func all(_ draft: RenameDraft, _ session: ProjectSession, _ reader: BookReader) -> RenameList {
        var draft = draft
        for row in list(draft, session, reader).rows { if case .everyone(let one) = row { draft.everyone[one.form] = true } }
        for place in places(list(draft, session, reader), .look) where place.canChange { draft.answers[place.id] = .change }
        return list(draft, session, reader)
    }

    /// "Old" is not a first name. Whatever stands around the name stays where it is.
    @Test(arguments: ["Vera", "Vera Lind"]) func wordsAroundANameStay(_ new: String) async throws {
        let (session, reader) = try await open([("paragraph", "Old Ilse sat down. Nobody spoke to Old Ilse. “Poor old Ilse,” said Tobin. YOUNG ILSE laughed.")])
        let list = all(try draft("Ilse Brandt", new, reader), session, reader)
        #expect(list.newName == new && list.forms.allSatisfy { $0.old != "Old" })
        try await session.rename(list, undoName: "Rename", keeping: "Before")
        #expect(text(session.project).contains("Old Vera sat down. Nobody spoke to Old Vera. “Poor old Vera,” said Tobin. YOUNG VERA laughed."))
        #expect(!text(session.project).localizedCaseInsensitiveContains("Ilse"))
        await session.close()
    }

    @Test func aNameThatStaysIsSaid() async throws {
        let (session, reader) = try await open([("paragraph", "“Brandt,” said Tobin, “come here.” Mrs. Brandt came.")])
        let list = list(try draft("Ilse Brandt", "Vera", reader), session, reader)
        #expect(list.rows.contains(.note("“Brandt” stays as it is in 3 places.")))
        await session.close()
    }

    @Test func aQuoteIsAskedAboutAndOlderVersionsAreAFootnote() async throws {
        let (session, reader) = try await open([("quote", "Ilse, the lamp is yours now.")])
        var draft = try draft("Ilse Brandt", "Vera Lind", reader)
        draft.everyone["Ilse"] = true
        let list = list(draft, session, reader)
        #expect(places(list, .look).map(\.reason).contains("In a quote"))
        #expect(list.rows.last == .note("Older versions of the book keep the name they have."))
        await session.close()
    }

    @Test func theChangeIsOneUndoAndKeepsWhatTheAuthorSaid() async throws {
        let (session, reader) = try await open(), before = session.project
        var draft = try draft("Ilse Brandt", "Vera Lind", reader)
        draft.everyone["Ilse"] = true
        let first = list(draft, session, reader)
        for place in places(first, .look) { draft.answers[place.id] = .change }
        let list = list(draft, session, reader)
        #expect(list.open == 0 && list.remark == nil)
        #expect(try await session.rename(list, undoName: "Rename everywhere", keeping: "Before") == 7)
        #expect(!text(session.project).contains("Ilse") && text(session.project).contains("In the morning Vera walked down to Vell."))
        #expect(session.project.authorAnswers.contains { if case .onlyOne("Vera", _) = $0 { true } else { false } })
        // The next reading finds them under the new name.
        try await wait { reader.isCurrent && reader.isAtRest }
        let reading = try #require(reader.reading)
        #expect(list.names.lazy.compactMap { reading.found(draft.item, called: $0) }.first.flatMap(reading.entity)?.label == "Vera Lind")
        #expect(session.undo() && session.project == before)
        await session.close()
    }

    /// Nobody waits for the next reading to see the new name, and an undo or a redo doesn't bring a wrong one back.
    @Test func theCardHasTheNewNameAtOnce() async throws {
        let (session, reader) = try await open()
        var draft = try draft("Ilse Brandt", "Vera Lind", reader)
        draft.everyone["Ilse"] = true
        for place in places(list(draft, session, reader), .look) { draft.answers[place.id] = .change }
        let list = list(draft, session, reader)
        func rename() async throws {
            try reader.expect(#require(list.newNames))
            try await session.rename(list, undoName: "Rename", keeping: "Before")
        }
        /// The heading, the names and the rows of everybody.
        func names() throws -> [String] {
            let reading = try #require(reader.reading), id = try #require(list.names.lazy.compactMap { reading.found(draft.item, called: $0) }.first)
            let card = try #require(StoryCard(id, in: reading, questions: reader.questions(about: id), follow: reader.place) { _ in "" })
            let rows = card.rows.compactMap { if case .words(let words) = $0, case .name(let name) = words.id { name } else { nil } }
            let cast = CastList(reading, ReadingWords(reading, nil, isPaused: false) { _ in "" }) { _ in "" }
            return [card.name] + rows + cast.rows.compactMap(\.entry).filter { $0.name.hasPrefix("Ilse") || $0.name.hasPrefix("Vera") }.map(\.name)
        }
        let old = ["Ilse Brandt", "Ilse Brandt", "Ilse", "Brandt", "Ilse Brandt"], new = ["Vera Lind", "Vera Lind", "Vera", "Lind", "Vera Lind"]
        #expect(try names() == old)
        try await rename()
        #expect(try !reader.isCurrent && names() == new)
        // Writing on in the same paragraph is no undo.
        let section = try #require(session.project.outline.sections(in: .body).first { session.project.sections[$0]?.plainText.contains("Vera Lind kept") ?? false })
        let start = try #require(session.project.sections[section]?.plainText.onlyPlace(of: "Vera Lind kept")).lowerBound
        try session.type("Then ", replacing: start..<start, in: section)
        #expect(try names() == new)
        #expect(session.undo() && session.undo())
        #expect(try names() == old)
        #expect(session.redo())
        #expect(try !reader.isCurrent && names() == new)
        try await wait { reader.isCurrent && reader.isAtRest }
        #expect(try names() == new)
        // The same after the reading knows the new name.
        #expect(session.undo())
        #expect(try !reader.isCurrent && names() == old)
        try await wait { reader.isCurrent && reader.isAtRest }
        #expect(try names() == old)
        await session.close()
    }

    /// A menu can be open, or a card be on its way, while the book is read again. Whoever is meant there is still the same one.
    @Test func anIdentityFromBeforeLeadsToThemAfterTheNextReading() async throws {
        let (session, reader) = try await open()
        var draft = try draft("Ilse Brandt", "Vera Lind", reader)
        draft.everyone["Ilse"] = true
        for place in places(list(draft, session, reader), .look) { draft.answers[place.id] = .change }
        let list = list(draft, session, reader), before = draft.item
        func name(_ id: ItemID) -> String? { reader.reading?.entity(id)?.label }
        try reader.expect(#require(list.newNames))
        try await session.rename(list, undoName: "Rename", keeping: "Before")
        #expect(!reader.isCurrent && name(before) == "Vera Lind")
        try await wait { reader.isCurrent && reader.isAtRest }
        let after = try #require(reader.reading?.record.entities.first { $0.label == "Vera Lind" }).id
        #expect(after != before && name(before) == "Vera Lind")
        #expect(self.list(RenameDraft(before), session, reader).title == "Rename Vera Lind")
        // Still so after one more reading, and in the other direction after an undo.
        let last = try #require(session.project.outline.all.last)
        try session.type("Then. ", replacing: 0..<0, in: last)
        try await wait { reader.isCurrent && reader.isAtRest }
        #expect(name(before) == "Vera Lind")
        #expect(session.undo() && session.undo())
        #expect(name(after) == "Ilse Brandt")
        try await wait { reader.isCurrent && reader.isAtRest }
        #expect(name(after) == "Ilse Brandt" && name(before) == "Ilse Brandt")
        await session.close()
    }

    /// Without a card of their own, somebody is known by their names. One that is left behind must not take the rest along.
    @Test func whoKeepsAPartOfTheOldNameIsSomebodyElse() async throws {
        let (session, reader) = try await open()
        var draft = try draft("Ilse Brandt", "Signe Vos", reader)
        draft.everyone["Ilse"] = true
        for place in places(list(draft, session, reader), .look) { draft.answers[place.id] = .keep }
        let list = list(draft, session, reader)
        try await session.rename(list, undoName: "Rename", keeping: "Before")
        #expect(text(session.project).contains("Brandt was the name"))
        func now() async throws -> String? {
            try await wait { reader.isCurrent && reader.isAtRest }
            let reading = try #require(reader.reading)
            return list.names.lazy.compactMap { reading.found(draft.item, called: $0) }.first.flatMap(reading.entity)?.label
        }
        #expect(try await now() == "Signe Vos")
        #expect(session.undo())
        #expect(try await now() == "Ilse Brandt")
        await session.close()
    }

    @Test func pinnedNotesAreAGroupOfTheirOwn() async throws {
        let (session, reader) = try await open(), draft = try draft("Ilse Brandt", "Vera Lind", reader)
        #expect(!list(draft, session, reader).rows.contains { if case .heading(let one) = $0 { one.group == .notes } else { false } })
        let at = PinPlace(x: 0, y: 0), note = try #require(try session.addPin(.note("Who has the key of Ilse Brandt?"), at: at))
        let clipping = try #require(try session.addPin(.clipping("Ilse Brandt was seen.", source: "Ilse Brandt"), at: at))
        try session.change("Tie") { project, ids in
            try project.tiePins(note, clipping, label: "Where Ilse Brandt was", ids: &ids)
            return nil
        }
        try await wait { reader.isCurrent && reader.isAtRest }
        var open = draft
        open.turned.insert(.notes)
        let shown = list(open, session, reader), places = places(shown, .notes)
        #expect(places.map(\.spot) == ["On the pinboard", "On a thread"] && places.map(\.answer) == [.change, .change] && places[0].id.place == .pinnedNote(note))
        open.answers[places[0].id] = .keep
        #expect(list(open, session, reader).count == shown.count - 1)
        try await session.rename(shown, undoName: "Rename", keeping: "Before")
        #expect(session.project.board?.pins.map(\.shows) == [.note("Who has the key of Vera Lind?"), .clipping("Ilse Brandt was seen.", source: "Ilse Brandt")])
        #expect(session.project.board?.threads.map(\.label) == ["Where Vera Lind was"])
        await session.close()
    }

    /// A label is offered like a note. What the author unticks keeps its name, and one undo brings the others back.
    @Test func labelsAreAmongTheNotes() async throws {
        let (session, reader) = try await open()
        let week = try #require(try session.addLabel(named: "Ilse’s week", .palette("sky"))), night = try #require(try session.addLabel(named: "Night of Ilse Brandt", .palette("sky")))
        try session.setLabel(week, of: .section(session.project.outline.all[0]))
        try await wait { reader.isCurrent && reader.isAtRest }
        var draft = try draft("Ilse Brandt", "Vera Lind", reader)
        draft.turned.insert(.notes)
        func labels() -> [String] { session.project.labels.filter { [week, night].contains($0.id) }.map(\.name.string) }
        let offered = places(list(draft, session, reader), .notes), before = session.project
        #expect(offered.map(\.spot) == ["Label", "Label"] && offered.map(\.answer) == [.change, .change] && offered.map(\.id.place) == [.labelName(week), .labelName(night)])
        draft.answers[offered[1].id] = .keep
        try await session.rename(list(draft, session, reader), undoName: "Rename", keeping: "Before")
        #expect(labels() == ["Vera’s week", "Night of Ilse Brandt"])
        #expect(session.project.label(of: .section(session.project.outline.all[0]))?.id == week)
        #expect(session.undo() && session.project == before)
        await session.close()
    }

    /// Nobody waits before they open the next list. It stays theirs, whenever the first change is made and the book is read again.
    @Test func aSecondListStaysWhenTheFirstChangeIsMade() async throws {
        let (session, reader) = try await open()
        let first = list(try draft("Ilse Brandt", "Vera Lind", reader), session, reader), turn = RenameTurn(), before = session.project
        var ends: [String] = []
        func start(_ list: RenameList) {
            turn.start(list, in: session, keeping: "Before") { end in
                switch end {
                case .made(let isListOver): ends.append(isListOver ? "made" : "made, and the second list stays")
                case .failed: ends.append("failed")
                }
            }
        }
        // Before anything is saved, the second list takes the first change back.
        start(first)
        #expect(turn.isUnderWay && turn.takeBack() && !turn.isUnderWay && !turn.takeBack())
        try await Task.sleep(for: .milliseconds(200))
        #expect(ends.isEmpty && session.project == before)

        // As soon as the change is there, but before all of it is over.
        var tobin = try draft("Tobin", "Soren", reader), again: RenameDraft?
        session.observe(turn) { _ in
            guard again == nil, let reading = reader.reading, let vera = reading.record.entities.first(where: { $0.label == "Vera Lind" }) else { return }
            _ = turn.takeBack()
            again = RenameDraft(vera.id)
            again?.name = "Signe Vos"
            again?.follow(in: reading)
            tobin.follow(in: reading)
        }
        try reader.expect(#require(first.newNames))
        start(first)
        try await wait { !ends.isEmpty }
        #expect(ends == ["made, and the second list stays"] && !turn.isUnderWay && !reader.isCurrent)

        // The next reading knows the first one only by the new name. A second list for the same one goes on with it too.
        try await wait { reader.isCurrent && reader.isAtRest }
        let reading = try #require(reader.reading)
        tobin.follow(in: reading)
        again?.follow(in: reading)
        let others = list(tobin, session, reader)
        #expect(others.title == "Rename Tobin" && others.count + others.open > 0)
        let second = list(try #require(again), session, reader)
        #expect(second.title == "Rename Vera Lind" && second.count > 0)
        start(second)
        try await wait { ends.count == 2 }
        #expect(ends.last == "made" && text(session.project).contains("Signe Vos kept"))
        await session.close()
    }

    /// Everything a book can have by now: pins, a card, a thread, a note jotted down for a question, a hole, a title page and chosen pages.
    @Test func oneUndoBringsTheSavedFileBackByteForByte() async throws {
        let (session, reader) = try await open([("paragraph", "The coat smelled of [what does the coat of Ilse Brandt smell of?].")])
        let ilse = try draft("Ilse Brandt", "Vera Lind", reader).item, hole = try #require(session.project.holes.first), at = PinPlace(x: 0, y: 0)
        try reader.confirm(ilse, as: .person)
        try session.change("Sample") { project, ids in
            (project.title, project.author, project.pages) = ("The lamp of Ilse Brandt", "Ilse Brandt", PagePlan(kind: .book, size: .a5))
            let card = project.addPin(.card(.item(ilse)), at: at, ids: &ids), words = project.addPin(.clipping("Ilse Brandt was seen."), at: at, ids: &ids)
            try project.tiePins(card, words, label: "Ilse Brandt again", ids: &ids)
            return nil
        }
        try session.write("Tar. Ilse Brandt mends boats.", in: .newPin(at, belongingTo: [.section(hole.section)]), at: nil)
        try await wait { reader.isCurrent && reader.isAtRest }

        func saved() throws -> [String: Data] {
            let place = desk.url.appending(path: UUID().uuidString)
            var copy = ProjectPackage(project: session.project)
            try copy.save(to: place)
            return try FileManager.default.subpathsOfDirectory(atPath: place.path).reduce(into: [:]) { $0[$1] = FileManager.default.contents(atPath: place.appending(path: $1).path) }
        }
        let before = session.project, file = try saved(), undos = session.history.past.count
        #expect(file.keys.contains("board.json") && file.keys.contains("project.json"))
        var draft = try draft("Ilse Brandt", "Vera Lind", reader)
        for place in places(list(draft, session, reader), .look) { draft.answers[place.id] = .change }
        draft.everyone["Ilse"] = true
        let list = list(draft, session, reader)
        try await session.rename(list, undoName: "Rename everywhere", keeping: "Before")

        // Nobody else's words, and otherwise nothing is left of the old name.
        let project = session.project, written = project.texts.map(\.text.string)
        #expect(written.filter { $0.contains("Ilse") } == [] && project.board?.pins.contains { $0.shows == .clipping("Ilse Brandt was seen.") } == true)
        #expect(project.title == "The lamp of Vera Lind" && project.author == "Vera Lind" && project.pages == before.pages && project.item(ilse)?.name == "Vera Lind")
        #expect(project.holes.map(\.words) == ["what does the coat of Vera Lind smell of?"] && written.contains("Tar. Vera Lind mends boats."))
        #expect(try session.history.past.count == undos + 1 && saved() != file)

        #expect(session.undo() && session.project == before && session.history.past.count == undos)
        #expect(try saved() == file)
        await session.close()
    }

    @Test func aProjectThatChangedIsLeftAlone() async throws {
        let (session, reader) = try await open(), list = list(try draft("Ilse Brandt", "Vera Lind", reader), session, reader)
        try session.type("Then. ", replacing: 0..<0, in: session.project.outline.all[0])
        let before = session.project
        await #expect(throws: RenamePlan.Failure.projectChanged) { try await session.rename(list, undoName: "Rename", keeping: "Before") }
        #expect(session.project == before)
        await session.close()
    }

    @Test func answersHoldWhereTheSentenceStillReadsTheSame() async throws {
        let (session, reader) = try await open([("paragraph", "Rain fell. “Another Ilse,” said Tobin. Nobody laughed.")])
        var draft = try draft("Ilse Brandt", "Vera Lind", reader)
        let place = try #require(places(list(draft, session, reader), .look).last), before = session.project
        draft.answers[place.id] = .change
        func typed(_ words: String, _ at: String) throws -> RenameDraft {
            guard case .block(let block) = place.id.place else { throw TookTooLong() }
            var project = before, ids = IdentityMaker(), copy = draft
            let section = try #require(place.section.flatMap { project.sections[$0] }), start = try #require(section.position(of: block)), text = section.blocks.first { $0.id == block }!.plainText
            let at = start + (text as NSString).range(of: at).location
            try project.type(words, replacing: at..<at, in: section.id, ids: &ids)
            copy.follow(from: before, to: project)
            return copy
        }
        #expect(try typed("Cold ", "Rain").answers.map { $0.key.from - place.id.from } == [5])
        #expect(try typed("They waited. ", "Nobody").answers == draft.answers)
        #expect(try typed("old ", "Tobin").answers.isEmpty)
        await session.close()
    }

    @Test func whatIsNewIsNoticed() async throws {
        let (session, reader) = try await open()
        let draft = try draft("Ilse Brandt", "Vera Lind", reader), old = list(draft, session, reader)
        #expect(!list(draft, session, reader).hasNews(since: old))
        try session.type("Ilse Brandt sang. ", replacing: 0..<0, in: session.project.outline.all[0])
        try await wait { reader.isCurrent && reader.isAtRest }
        #expect(list(draft, session, reader).hasNews(since: old))
        await session.close()
    }

    @Test func aNameSomebodyHasIsAskedAboutFirst() async throws {
        let (session, reader) = try await open()
        var draft = try draft("Ilse Brandt", "Greta Holm", reader)
        draft.everyone["Ilse"] = true
        #expect(!list(draft, session, reader).canChange)
        #expect(list(draft, session, reader).rows.contains { if case .taken(let one) = $0 { one.question == "Is Greta Holm the same person?" } else { false } })
        draft.isSame["Greta Holm"] = true
        #expect(list(draft, session, reader).canChange)
        // Not the same: two with one name from now on, and the app still knows which is which.
        draft.isSame["Greta Holm"] = false
        try await session.rename(list(draft, session, reader), undoName: "Rename", keeping: "Before")
        try await wait { reader.isCurrent && reader.isAtRest }
        #expect(reader.reading!.record.entities.count { $0.names.contains { $0.text.hasPrefix("Greta") } } == 2)
        await session.close()
    }

    @Test func aHoleChangesWithTheRest() async throws {
        let (session, reader) = try await open([("paragraph", "[Ilse Brandt meets the keeper here]")])
        let list = list(try draft("Ilse Brandt", "Vera Lind", reader), session, reader)
        #expect(list.changes.count { $0.old == "Ilse Brandt" } == 2)
        await session.close()
    }

    @Test func theWordsOnThePageSayWhoIsMeant() async throws {
        let (session, reader) = try await open(), section = try #require(session.project.sections[session.project.outline.all[0]])
        let text = section.blocks[0].plainText as NSString, ilse = text.range(of: "Ilse Brandt")
        #expect(reader.name(at: .init(section: section.id, range: ilse.location..<ilse.upperBound)).flatMap { reader.reading?.entity($0) }?.label == "Ilse Brandt")
        #expect(reader.name(at: .init(section: section.id, range: 14..<18)) == nil)
        await session.close()
    }
}
