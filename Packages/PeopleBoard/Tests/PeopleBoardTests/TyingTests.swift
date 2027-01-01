import AppKit
@testable import BoardSurface
import PinboardPage
import ProjectModel
import ProjectSession
import StoryCards
import StoryFacts
import StoryMemory
import StoryReading
import Testing
@testable import PeopleBoard

/// Ties the author sets right or adds where they see them, without a window.
@MainActor @Suite(.serialized) struct TyingTests {
    private func menu(_ stage: Stage, _ one: String, _ two: String) throws -> NSMenu {
        var shown: NSMenu?
        stage.page.showMenu = { menu, _ in shown = menu }
        let from = try stage.name(one), to = try stage.name(two)
        #expect(stage.page.board(stage.board, mayTie: from, to: to))
        stage.page.board(stage.board, didTie: from, to: to)
        return try #require(shown)
    }

    private func choose(_ title: String, _ menu: NSMenu) throws {
        let index = menu.indexOfItem(withTitle: title)
        try #require(index >= 0, "\(menu.items.map(\.title))")
        menu.performActionForItem(at: index)
    }

    private func label(_ stage: Stage) -> [String?] { stage.page.lines.threads.map(\.label) }

    @Test func aThreadBetweenTwoAsksWhatTheyAre() async throws {
        let stage = try await Stage(["Mara Voss saw Tobin Hale. They met Ilse Brandt and Nils Arden."], ["Mara Voss", "Tobin Hale", "Ilse Brandt", "Nils Arden"])
        let before = stage.session.project, list = try menu(stage, "Mara Voss", "Tobin Hale")
        #expect(list.items.filter { !$0.isSeparatorItem }.map(\.title) == ["Mara Voss and Tobin Hale", "Parent of Tobin Hale", "Brother or sister", "Married", "Friends", "Own word…"])
        #expect(stage.session.project == before && list.items.allSatisfy { $0.state == .off }, "Nothing happens until something is chosen")
        try choose("Friends", list)
        try await stage.settle()
        // It is there to be seen, though only family always is.
        let line = try #require(stage.board.contents.threads.first)
        #expect(line.label == "friends" && stage.board.picked == [line.id] && line.keepsWords)
        #expect(try #require(stage.page.paper(for: line.id)).parts.map(\.isAuthors) == [true])
        #expect(try menu(stage, "Tobin Hale", "Mara Voss").items.filter { $0.state == .on }.map(\.title) == ["Friends"], "From both ends")
        let once = stage.session.project
        try choose("Friends", menu(stage, "Mara Voss", "Tobin Hale"))
        #expect(stage.session.project == once, "It is so already")
        stage.session.undo()
        try await stage.settle()
        stage.page.refresh()
        #expect(stage.session.project == before && stage.page.lines.threads.isEmpty, "One undo")
    }

    @Test func theFirstOneIsTheParent() async throws {
        let stage = try await Stage(["Mara Voss saw Tobin Hale. They met Ilse Brandt and Nils Arden."], ["Mara Voss", "Tobin Hale", "Ilse Brandt", "Nils Arden"])
        try choose("Parent of Tobin Hale", menu(stage, "Mara Voss", "Tobin Hale"))
        try await stage.settle()
        #expect(try stage.reader.reading?.ties.map { [$0.one, $0.two] } == [[stage.id("Mara Voss"), stage.id("Tobin Hale")]])
        #expect(try stage.thing("Tobin Hale").frame.minY > stage.thing("Mara Voss").frame.maxY)
        // The two can only be one of these to each other.
        try choose("Brother or sister", menu(stage, "Tobin Hale", "Mara Voss"))
        try await stage.settle()
        #expect(stage.reader.reading?.ties.map(\.relation) == [.siblings] && stage.session.project.decisions.count { $0.kind == .related } == 1)
    }

    @Test func anyWordWillDo() async throws {
        let stage = try await Stage(["Mara Voss saw Tobin Hale."], ["Mara Voss", "Tobin Hale"]), mara = try stage.id("Mara Voss"), tobin = try stage.id("Tobin Hale")
        let world = try #require(stage.reader.reading?.entity(mara)).world
        func write(_ words: String) -> WordsField {
            let field = stage.page.wordField(mara, tobin, in: world, "Mara Voss", "Tobin Hale")
            _ = field.view
            field.field.stringValue = words
            _ = field.control(field.field, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:)))
            return field
        }
        let before = stage.session.project, wrong = write("met her at 7 in the harbour")
        #expect(!wrong.problem.isHidden && wrong.problem.stringValue == "Up to four words, without numbers." && stage.session.project == before)
        wrong.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        #expect(wrong.problem.isHidden)
        wrong.panelIsGone()
        _ = write("  ")
        #expect(stage.session.project == before)
        _ = write("Godmother")
        try await stage.settle()
        #expect(label(stage) == ["godmother"] && stage.page.lines.threads[0].name == "Mara Voss is Tobin Hale’s godmother")
        stage.session.undo()
        try await stage.settle()
        // A daughter is the other way round.
        _ = write("daughter")
        try await stage.settle()
        #expect(stage.reader.reading?.ties.map { [$0.one, $0.two] } == [[tobin, mara]] && stage.reader.reading?.ties.map(\.relation) == [.parent])
    }

    @Test func onlyPeopleWithANameAreTied() async throws {
        let stage = try await Books.small(), isolde = try stage.name("Isolde"), father = try stage.name("Isolde", "father"), tobin = try stage.name("Tobin")
        let page = stage.page, board = stage.board
        #expect(page.board(board, mayTie: isolde, to: nil) && page.board(board, mayTie: isolde, to: tobin))
        #expect(!page.board(board, mayTie: father, to: nil) && !page.board(board, mayTie: isolde, to: father) && !page.board(board, mayTie: isolde, to: isolde))
        #expect(!page.board(board, mayTie: page.lines.threads[0].id, to: nil))
    }

    /// The same answer, kept in the same place, whether it is given on the card or on the board.
    @Test func thatsNotRightIsTheAnswerOfTheCard() async throws {
        let stage = try await Books.small(), edda = try stage.id("Edda Lund"), before = stage.session.project
        let line = try #require(stage.page.lines.lines.first { $0.value.contains { $0.relation == .siblings } }), reading = try #require(stage.reader.reading)
        let card = try #require(StoryCard(edda, in: reading, questions: [], follow: stage.reader.place, chapter: stage.desk.chapter))
        let paper = try #require(stage.page.paper(for: line.key))
        #expect(paper.parts.count == 1 && card.corrections.contains { $0.answer == .family(stage.page.answer(paper.parts[0].no!, isTrue: false)!) }, "\(card.corrections.map(\.title))")
        _ = paper.view
        #expect(paper.buttons.last?.words == "That’s not right" && paper.buttons.last?.accessibilityLabel()?.contains("Edda Lund") == true)
        paper.buttons.last?.onPress()
        try await stage.settle()
        #expect(!stage.page.lines.lines.keys.contains(line.key) && stage.session.project.decisions.last?.kind == .notRelated)
        stage.session.undo()
        try await stage.settle()
        stage.page.refresh()
        #expect(stage.session.project == before && stage.page.lines.lines.keys.contains(line.key))
        // What the author said themselves can be taken back the same way.
        let friends = try #require(stage.page.lines.threads.first { $0.label == "friends" }), own = try #require(stage.page.paper(for: friends.id))
        _ = own.view
        own.buttons.last?.onPress()
        try await stage.settle()
        #expect(!stage.page.lines.threads.contains { $0.label == "friends" })
        // Nobody is known to whom one could say no.
        let parts = stage.page.lines.lines.keys.compactMap(stage.page.paper).flatMap(\.parts), unnamed = parts.filter { $0.sentence.hasSuffix("has no name yet") }
        #expect(!unnamed.isEmpty && parts.allSatisfy { ($0.no == nil) == $0.sentence.hasSuffix("has no name yet") })
    }
}
