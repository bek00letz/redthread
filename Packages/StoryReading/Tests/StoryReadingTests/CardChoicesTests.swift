import Foundation
import InventedText
import PracticeBook
import ProjectModel
import ProjectSession
import StoryCards
import Testing
@testable import StoryReading

@MainActor @Suite(.serialized)
struct CardChoicesTests {
    let desk: Desk
    init() throws { desk = try Desk() }

    private func words(_ text: String, in project: Project) throws -> (Passage, SectionID) {
        for id in project.outline.all {
            guard let section = project.sections[id] else { continue }
            let at = (section.plainText as NSString).range(of: text)
            guard at.location != NSNotFound else { continue }
            let start = section.location(at: at.location)
            return (try #require(project.passage(in: start.block, start.offset..<(start.offset + at.length))), id)
        }
        throw TookTooLong()
    }

    @Test("Words of the page can go on any card, and on that of whoever the paragraph is about first")
    func likeliest() async throws {
        let session = try desk.open(try InventedText.cast()), reader = BookReader(session, nil)
        try await wait { reader.isAtRest }
        let reading = try #require(reader.reading)
        func choices(_ text: String) throws -> CardChoices {
            let (passage, section) = try words(text, in: session.project)
            return CardChoices(for: passage, in: section, reading, session.project, follow: reader.place)
        }
        #expect(try choices("a brass key").likely.map(\.name) == ["Tobin", "Vell"])
        #expect(try choices("a scar on her left hand").likely.map(\.name) == ["Greta Holm", "Ilse Brandt"])
        let key = try choices("a brass key")
        #expect(Set(key.all.map(\.id)) == Set(reading.order) && key.all.count == reading.order.count, "Nobody is left out, and nobody is there twice")
        #expect(key.all.allSatisfy { !$0.kinds.isEmpty })

        // What the author wrote since the reading moves the words, and they still belong to the same paragraph.
        let (_, section) = try words("a brass key", in: session.project)
        try session.change("Typing") { project, ids in
            try project.type("Late. ", replacing: 0..<0, in: section, ids: &ids)
            return nil
        }
        #expect(try choices("a brass key").likely.first?.name == "Tobin")
    }

    @Test("Where a paragraph names nobody, whoever was named last before it comes first")
    func unnamed() async throws {
        var ids = IdentityMaker(), project = Project(id: ids.make(), title: "Boats")
        let section = try project.addSection(role: .chapter, title: "One", ids: &ids)
        try project.type("“You are late,” said Marek. Marek did not look up.\n“Papers,” said Greta.\nThe salt in his hair was white.\n“Go on,” said Jorrit.", replacing: 0..<0, in: section, ids: &ids)
        let session = try desk.open(project), reader = BookReader(session, nil)
        try await wait { reader.isAtRest }
        let (passage, home) = try words("The salt in his hair", in: session.project)
        let choices = CardChoices(for: passage, in: home, try #require(reader.reading), session.project, follow: reader.place)
        #expect(choices.likely.map(\.name) == ["Greta"] && Set(choices.others.map(\.name)) == ["Marek", "Jorrit"])
    }
}
