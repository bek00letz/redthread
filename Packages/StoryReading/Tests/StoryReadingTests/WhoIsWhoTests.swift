import Foundation
import PracticeBook
import ProjectModel
import ProjectSession
import StoryCards
import StoryFacts
import StoryMemory
import Testing
@testable import StoryReading

/// Which cards may be one person. All of it is asked and none of it assumed, so what isn't asked counts as much.
@MainActor @Suite(.serialized)
final class WhoIsWhoTests {
    /// One for each book, because all of them have the same identity.
    private var desks: [Desk] = []

    /// Reads chapters with the plain rules alone.
    private func open(_ chapters: String...) async throws -> BookReader {
        var ids = IdentityMaker(Dice(3)), project = Project(id: ids.make(), title: "Trial")
        for text in chapters {
            let id = try project.addSection(role: .chapter, ids: &ids)
            let blocks = text.split(separator: "\n").map { TextBlock(id: ids.make(), text: ExactString(String($0))) }
            try project.setSection(ProjectSection(header: project.sections[id]!.header, scenes: [ProjectScene(id: ids.make(), blocks: blocks)]))
        }
        let desk = try Desk()
        desks.append(desk)
        let reader = BookReader(try desk.open(project), model: nil, conditions: Weather(), pace: .hurried)
        try await wait { reader.reading != nil && reader.isAtRest }
        return reader
    }

    /// Everybody asked about, and whom they may be: "Lizzy: Elizabeth Harrow".
    private func asked(_ reader: BookReader) -> [String] {
        reader.questions.compactMap { question in
            guard case .who(let memory) = question.subject else { return nil }
            let entity = reader.reading!.entity
            func name(_ id: ItemID) -> String { entity(id)?.label ?? "?" }
            return switch memory.subject {
            case .same(let one, let two): "\(name(one)): \(name(two))"
            case .which(let one, let options): "\(name(one)): \(options.map(name).sorted().joined(separator: ", "))"
            default: nil
            }
        }.sorted()
    }

    static let elizabeth = "Elizabeth Harrow put down her cup. Elizabeth Harrow had never liked tea.\n“Come in, Lizzy,” said Oda Crane. “Do sit, Lizzy.”"

    @Test func aShortFormIsAskedAboutAndNeverJoined() async throws {
        let reader = try await open(Self.elizabeth)
        #expect(asked(reader) == ["Lizzy: Elizabeth Harrow"])
        #expect(reader.reading!.record.entities.count { $0.names.contains { ["Lizzy", "Elizabeth Harrow"].contains($0.text) } } == 2)
        let question = try #require(reader.questions.first)
        // Where both are named close to each other, and not where each comes first in the book.
        #expect(question.passages.map(\.quote.string) == ["Lizzy", "Elizabeth Harrow"])
        #expect(question.replies == [.yes, .no, .notThisOne])
    }

    @Test(arguments: [Reply.yes, .no, .notThisOne]) func everyAnswerIsKept(_ reply: Reply) async throws {
        let reader = try await open(Self.elizabeth)
        try reader.answer(try #require(reader.questions.first), reply)
        try await wait { reader.isAtRest }
        #expect(asked(reader).isEmpty)
        let cards = reader.reading!.record.entities.filter { $0.names.contains { ["Lizzy", "Elizabeth Harrow"].contains($0.text) } }
        #expect(cards.count == (reply == .yes ? 1 : 2))
    }

    @Test func whoeverIsNamedBesideTheOtherIsSomebodyElse() async throws {
        #expect(asked(try await open(Self.elizabeth + "\nLizzy and Elizabeth walked home.")).isEmpty)
        #expect(asked(try await open(Self.elizabeth + "\nElizabeth Harrow, called Lizzy by everybody, walked home.")) == ["Lizzy: Elizabeth Harrow"])
    }

    @Test func otherNamesSpeakAgainstIt() async throws {
        // Another family, a rank, and a man.
        #expect(asked(try await open("Elizabeth Harrow put down her cup. Lizzy Crane came in. Lizzy Crane laughed. Elizabeth Harrow did not.")).isEmpty)
        let lady = try await open("Lady Catherine Vane put down her cup. Lady Catherine sighed.\n“Come in, Kitty,” said Oda Crane. “Do sit, Kitty.”")
        #expect(lady.reading!.record.entities.contains { $0.label == "Kitty" } && asked(lady).isEmpty)
        #expect(asked(try await open("Mr. Harrow lit his pipe. Mr. Harrow coughed.\nElizabeth Harrow put down her cup. Elizabeth Harrow had never liked tea.")).isEmpty)
    }

    @Test func aMotherIsNotHerDaughter() async throws {
        let story = "Mrs. Vance opened the gate. Mrs. Vance had no lamp.\nIlse Vance put down her cup. Ilse Vance had never liked tea."
        #expect(asked(try await open(story)) == ["Mrs. Vance: Ilse Vance"])
        #expect(asked(try await open(story + "\n“Mrs. Vance is my mother,” said Ilse.")).isEmpty)
        #expect(asked(try await open(story + "\nIlse Vance had not seen her mother for a week.")).isEmpty)
    }

    @Test func aFullNameIsFoundBehindATitle() async throws {
        let story = "Mr. Darrow lit his pipe. Mr. Darrow coughed.\nEdmund Darrow opened his letter. Clara Darrow put down her cup. Edmund Darrow was late."
        #expect(asked(try await open(story)) == ["Mr. Darrow: Edmund Darrow"])
    }

    @Test func aColonelIsNotJoinedByAFirstName() async throws {
        let reader = try await open("Mr. Edmund Darrow lit his pipe. Mr. Edmund Darrow coughed.\nColonel Edmund opened the door. Colonel Edmund had a cold.")
        #expect(reader.reading!.record.entities.count { $0.kind == .known(.person) } == 2)
        #expect(asked(reader).isEmpty)
    }

    /// Of several, those who were refused are not offered again, and a question put away stays away with fewer left.
    @Test func whoWasRefusedIsNoChoiceAnyMore() async throws {
        let story = "Catherine Harrow put down her cup. Catherine Harrow had never liked tea.\nKatherine Crane opened her letter. Katherine Crane was late.\n“Come in, Kitty,” said Oda Bell. “Do sit, Kitty.”"
        for reply in [Reply.no, .notThisOne] {
            let reader = try await open(story)
            #expect(asked(reader) == ["Kitty: Catherine Harrow, Katherine Crane"])
            try reader.answer(try #require(reader.questions.first), reply)
            try await wait { reader.isAtRest }
            #expect(asked(reader).isEmpty)
        }
        let reader = try await open(story)
        try reader.keep(.different("Kitty", "Katherine Crane", in: reader.reading!.record.entities[0].world))
        try await wait { reader.isAtRest }
        #expect(asked(reader) == ["Kitty: Catherine Harrow"])
    }

    // MARK: Family

    static let couple = "Mrs. Holm put down her cup. Mrs. Holm waited for her husband.\nMr. Holm lit his pipe. Mr. Holm thought of his wife."

    private func ties(_ reader: BookReader) -> [Tie] { reader.questions.compactMap { if case .family(let tie) = $0.subject { tie } else { nil } } }

    private func card(_ name: String, _ reader: BookReader) throws -> StoryCard {
        let reading = reader.reading!, one = try #require(reading.record.entities.first { $0.label == name })
        return try #require(StoryCard(one.id, in: reading, questions: reader.questions(about: one.id), follow: reader.place, chapter: { _ in "One" }))
    }

    @Test func twoHalvesOfOneTieAreAskedAbout() async throws {
        let reader = try await open(Self.couple)
        #expect(ties(reader).map(\.relation) == [.married])
        // Each card asks from its own side, and says nothing before the author does.
        let his = try card("Mr. Holm", reader), hers = try card("Mrs. Holm", reader)
        #expect(his.question?.words == "Is Mrs. Holm Mr. Holm’s wife?")
        #expect(hers.question?.words == "Is Mr. Holm Mrs. Holm’s husband?")
        #expect(his.question?.quotes.map(\.sentence.words).sorted() == ["her husband", "his wife"])
        #expect(!his.rows.contains { if case .card = $0 { true } else { false } })
    }

    @Test(arguments: [Reply.yes, .no, .notThisOne]) func whatIsSaidOfFamilyIsKept(_ reply: Reply) async throws {
        let reader = try await open(Self.couple)
        let question = try #require(reader.questions.first { if case .family = $0.subject { true } else { false } })
        try reader.answer(question, reply)
        #expect(ties(reader).isEmpty)
        try await wait { reader.isAtRest }
        #expect(ties(reader).isEmpty)
        let last = try #require(reader.session.project.decisions.last)
        #expect(last.kind == (reply == .yes ? .related : reply == .no ? .notRelated : .neverAsk))
        #expect(last.answer == (reply == .notThisOne ? "related" : "married"))

        let his = try card("Mr. Holm", reader)
        let shown = his.rows.compactMap { if case .card(_, let name, let heading) = $0 { "\(heading): \(name)" } else { nil } }
        #expect(shown == (reply == .yes ? ["Family and friends: Mrs. Holm, wife"] : []))
        // A yes can be taken back on the card, and isn't asked again then.
        let back = his.corrections.first { $0.title == "Mrs. Holm isn’t Mr. Holm’s wife" }
        #expect((back != nil) == (reply == .yes))
        guard case .family(let answer)? = back?.answer else { return }
        try reader.keep(answer)
        try await wait { reader.isAtRest }
        #expect(ties(reader).isEmpty && reader.session.project.decisions.map(\.kind) == [.notRelated])
    }

    /// What the author said goes by names. Between a new name and the next reading, family stays on the card, and can be taken back.
    @Test func familyStaysOnTheCardWithANewName() async throws {
        let reader = try await open(Self.couple), session = reader.session
        try reader.answer(try #require(ties(reader).first.flatMap { tie in reader.questions.first { $0.subject == .family(tie) } }), .yes)
        try await wait { reader.isAtRest }
        var draft = RenameDraft(try #require(reader.reading?.record.entities.first { $0.label == "Mr. Holm" }).id)
        draft.name = "Mr. Crane"
        for _ in 0..<2 {
            let list = RenameList(draft, after: nil, in: reader.reading!, project: session.project) { _ in "One" }
            for case .place(let place) in list.rows where place.group == .look { draft.answers[place.id] = .change }
            for case .everyone(let one) in list.rows { draft.everyone[one.form] = true }
        }
        let list = RenameList(draft, after: nil, in: reader.reading!, project: session.project) { _ in "One" }
        try reader.expect(#require(list.newNames))
        try await session.rename(list, undoName: "Rename", keeping: "Before")
        #expect(!reader.isCurrent)
        for _ in 0..<2 {
            let his = try card("Mr. Crane", reader), hers = try card("Mrs. Holm", reader)
            #expect(his.rows.contains { if case .card(_, "Mrs. Holm, wife", _) = $0 { true } else { false } })
            #expect(hers.rows.contains { if case .card(_, "Mr. Crane, husband", _) = $0 { true } else { false } })
            let back = his.corrections.compactMap { if case .family(let answer) = $0.answer { Set(answer.names) } else { nil } }
            #expect(back == [["Mr. Crane", "Mrs. Holm"]])
            try await wait { reader.isCurrent && reader.isAtRest }
        }
        await session.close()
    }

    @Test func aTieNeedsBothHalvesAndOneName() async throws {
        #expect(ties(try await open("Mrs. Holm put down her cup. Mrs. Holm waited for her husband.\nMr. Holm lit his pipe. Mr. Holm coughed.")).isEmpty)
        #expect(ties(try await open(Self.couple.replacingOccurrences(of: "Mr. Holm", with: "Mr. Crane"))).isEmpty)
        // Neither of two who may be one person is the other's sister.
        let sisters = "Ada Holm put down her cup. Ada Holm waited for her sister.\nMiss Holm opened her letter. Miss Holm thought of her sister."
        let reader = try await open(sisters)
        #expect(asked(reader) == ["Miss Holm: Ada Holm"] && ties(reader).isEmpty)
        try reader.answer(try #require(reader.questions.first), .no)
        try await wait { reader.isAtRest }
        #expect(ties(reader).map(\.relation) == [.siblings])
    }

    /// The name says it, so nothing is asked. The author can still say no.
    @Test func mrsJohnHolmIsMarriedToJohnHolm() async throws {
        let story = "Mr. John Holm lit his pipe. Mr. John Holm thought of his wife.\nMrs. John Holm put down her cup. Mrs. John Holm waited for her husband."
        let reader = try await open(story)
        #expect(asked(reader).isEmpty && ties(reader).isEmpty)
        func family(_ name: String) throws -> [String] { try card(name, reader).rows.compactMap { if case .card(_, let name, _) = $0 { name } else { nil } } }
        #expect(try family("Mr. John Holm") == ["Mrs. John Holm, wife"])
        #expect(try family("Mrs. John Holm") == ["Mr. John Holm, husband"])
        let back = try #require(card("Mr. John Holm", reader).corrections.first { $0.title == "Mrs. John Holm isn’t Mr. John Holm’s wife" })
        guard case .family(let answer) = back.answer else { Issue.record("No answer about family"); return }
        try reader.keep(answer)
        try await wait { reader.isAtRest }
        #expect(try family("Mr. John Holm").isEmpty && ties(reader).isEmpty)
    }

    /// Where the title doesn't settle whose name it is, the book may: here Tobin is he.
    @Test func theBookSaysWhoseNameItIs() async throws {
        let wife = "\nMrs. Tobin Hale put down her cup. Mrs. Tobin Hale waited."
        let his = try await open("Tobin Hale lit his pipe. Tobin Hale took off his coat. Tobin Hale rubbed his hands." + wife)
        #expect(asked(his).isEmpty && his.reading!.facts.ties.count { $0.basis == .name } == 1)
        let hers = try await open("Tobin Hale opened her letter. Tobin Hale took off her coat. Tobin Hale rubbed her hands." + wife)
        #expect(asked(hers).count == 1 && !hers.reading!.facts.ties.contains { $0.basis == .name })
    }

    /// Whoever married a Holm has a sister of another name.
    @Test func herSisterHasNotHerHusbandsName() async throws {
        #expect(ties(try await open("Mrs. Holm put down her cup. Mrs. Holm waited for her sister.\nAda Holm opened her letter. Ada Holm thought of her sister.")).isEmpty)
    }

    /// Eliza and Betty are both short for Elizabeth. Where nobody is called that, only a family name speaks for one person.
    @Test func twoShortFormsNeedMoreThanEachOther() async throws {
        #expect(asked(try await open("Eliza Crane put down her cup. Eliza Crane had never liked tea.\n“Come in, Betty,” said Oda Bell. “Do sit, Betty.”")).isEmpty)
    }

    @Test func aParentComesFirst() async throws {
        let reader = try await open("Ada Holm put down her cup. Ada Holm waited for her father.\nMr. Holm lit his pipe. Mr. Holm thought of his daughter.")
        #expect(ties(reader).map(\.relation) == [.parent])
        #expect(try card("Ada Holm", reader).question?.words == "Is Mr. Holm Ada Holm’s father?")
        #expect(try card("Mr. Holm", reader).question?.words == "Is Ada Holm Mr. Holm’s daughter?")
    }
}
