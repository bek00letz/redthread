import Foundation
import PracticeBook
import ProjectModel
import ProjectSession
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
}
