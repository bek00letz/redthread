import Foundation
import InventedText
import ProjectModel
import Testing
@testable import ProjectSession

/// Looking at a place is never a selection, so what the author comes back to is a caret.
@Suite("Where the author was")
struct WritingPlaceTests {
    @Test("Coming back, nothing is selected, and the caret is where the selection ended", arguments: [0, 1, 7, 100_000])
    func caret(selected: Int) throws {
        let project = try InventedText.novel(), section = try #require(project.sections.values.first { $0.blocks.count > 2 })
        let start = try #require(section.position(of: section.blocks[1].id)), top = section.spot(at: 0)
        let place = WritingPlace(section: section.id, caret: section.spot(at: start), selected: selected, top: top, topDistance: 12)
        let back = place.caretAlone(in: project)
        #expect(back.selected == 0 && back.top == top && back.topDistance == 12)
        #expect(section.position(of: back.caret) == min(start + selected, section.length - 1))
        #expect(back.caretAlone(in: project) == back)
    }

    @Test("A place in a chapter that is gone is still a caret")
    func gone() throws {
        let project = try InventedText.novel(), spot = WritingPlace.Spot(block: BlockID(UUID()), offset: 3)
        let place = WritingPlace(section: SectionID(UUID()), caret: spot, selected: 4)
        #expect(place.caretAlone(in: project) == WritingPlace(section: try #require(SectionID(place.section)), caret: spot))
    }

    @Test("Marked words go along with edits beside them, and are let go when somebody writes in them")
    func moved() {
        let words = 10..<15
        #expect(words.moved(byReplacing: 2..<4, growth: 3) == 13..<18)
        #expect(words.moved(byReplacing: 10..<10, growth: 1) == 11..<16)
        #expect(words.moved(byReplacing: 15..<15, growth: 1) == words)
        #expect(words.moved(byReplacing: 12..<12, growth: 1) == nil)
        #expect(words.moved(byReplacing: 14..<20, growth: -6) == nil)
        #expect(words.moved(byReplacing: 0..<30, growth: 0) == nil)
    }
}
