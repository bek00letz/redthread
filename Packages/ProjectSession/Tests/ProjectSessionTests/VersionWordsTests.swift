import Foundation
import ProjectFile
import ProjectModel
import Testing

@testable import ProjectSession

@Suite("Older versions in words and marks") struct VersionWordsTests {
    private func section(_ paragraphs: [String], id: SectionID = SectionID(UUID()), blocks: [BlockID]? = nil) -> ProjectSection {
        ProjectSection(header: SectionHeader(id: id, role: .chapter), opening: paragraphs.enumerated().map { index, text in
            TextBlock(id: blocks?[index] ?? BlockID(UUID()), text: ExactString(text))
        })
    }

    private func marked(_ old: [String], _ new: [String]) -> MarkedSection {
        let blocks = (0..<max(old.count, new.count)).map { _ in BlockID(UUID()) }
        return MarkedSection(from: section(old, blocks: blocks), to: section(new, blocks: blocks))!
    }

    private func words(_ page: MarkedSection, _ mark: MarkedSection.Mark) -> [String] {
        let text = page.section.plainText as NSString
        return page.stretches.filter { $0.mark == mark }.map { text.substring(with: NSRange($0.range)) }
    }

    /// The page without what one mark covers.
    private func text(_ page: MarkedSection, without mark: MarkedSection.Mark) -> String {
        let text = NSMutableString(string: page.section.plainText)
        for stretch in page.stretches.reversed() where stretch.mark == mark { text.deleteCharacters(in: NSRange(stretch.range)) }
        return text as String
    }

    @Test func changedWordsStandWhereTheyWere() {
        let page = marked(["The boat was red and very old."], ["The boat was blue and very old."])
        #expect(page.section.plainText == "The boat was redblue and very old.\n")
        #expect(words(page, .cut) == ["red"])
        #expect(words(page, .added) == ["blue"])
        #expect(!page.isMostlyRewritten)
    }

    @Test func neighbouringWordsAreOneChange() {
        let page = marked(["She rowed the small boat home before dark came."], ["She rowed an old ship home before dark came."])
        #expect(words(page, .cut) == ["the small boat"])
        #expect(words(page, .added) == ["an old ship"])
    }

    @Test("Leaving out the added words gives the older text, leaving out the cut ones the newer", arguments: [
        ("One two three.", "One three."), ("Wait", "Wait, please."), ("", "Something."), ("Something.", ""),
        ("Он ушёл домой.", "Он пришёл домой."), ("潮が引いた。舟は赤い。", "潮が引いた。舟は青い。"), ("👩‍👩‍👧 went out", "👩‍👩‍👦 went out"),
        ("Nothing alike at all here", "Quite another sentence instead"),
        ("She met [her aunt's name] there.", "She met Ilse there."), ("She met Ilse there.", "She met [her aunt's name] there."),
    ]) func bothTextsAreInIt(old: String, new: String) {
        let page = marked([old, "The end."], [new, "The end."])
        func plain(_ text: String) -> String { text.split(separator: "\n").joined(separator: "\n") }
        #expect(plain(text(page, without: .added)) == plain("\(old)\nThe end."))
        #expect(plain(text(page, without: .cut)) == plain("\(new)\nThe end."))
    }

    @Test func aRewrittenChapterSaysSo() {
        let page = marked(["The tide went out before anyone woke.", "Nobody said a word."], ["It rained.", "The market opened late that day, as always."])
        #expect(page.isMostlyRewritten)
        #expect(!marked(["The same words."], ["The same words."]).hasMarks)
    }

    @Test func bracketsSaidToBeNoHoleAreNoChange() throws {
        var project = Project(id: ProjectID(UUID())), ids = IdentityMaker()
        let chapter = try project.addSection(role: .chapter, ids: &ids)
        try project.type("He wrote [sic] on it.", replacing: 0..<0, in: chapter, ids: &ids)
        let before = project.sections[chapter]
        try project.setHole(false, at: 9, in: chapter)
        #expect(project.sections[chapter] != before)
        let page = try #require(MarkedSection(from: before, to: project.sections[chapter]))
        #expect(!page.hasMarks && page.section.plainText == "He wrote [sic] on it.\n" && page.section.holes.isEmpty)
    }

    @Test func aMovedParagraphNeverSharesAnIdentityWithItself() {
        let blocks = (0..<3).map { _ in BlockID(UUID()) }, id = SectionID(UUID())
        let old = section(["First one here.", "Second one here.", "Third one here."], id: id, blocks: blocks)
        let new = section(["Third one here.", "First one here.", "Second one here."], id: id, blocks: [blocks[2], blocks[0], blocks[1]])
        let page = MarkedSection(from: old, to: new)!
        #expect(Set(page.section.blocks.map(\.id)).count == page.section.blocks.count)
        #expect(words(page, .cut) == ["Third one here."] && words(page, .added) == ["Third one here."])
    }

    @Test func aSceneBreakThatIsGoneIsMarked() {
        func scene(_ text: String) -> ProjectScene { ProjectScene(id: SceneID(UUID()), blocks: [TextBlock(id: BlockID(UUID()), text: ExactString(text))]) }
        let one = scene("One."), two = scene("Two.")
        let header = SectionHeader(id: SectionID(UUID()), role: .chapter)
        let old = ProjectSection(header: header, scenes: [one, two])
        let new = ProjectSection(header: header, scenes: [ProjectScene(header: one.header, blocks: one.blocks + two.blocks)])
        #expect(MarkedSection(from: old, to: new)?.sceneBreaks == [5: .cut])
        #expect(MarkedSection(from: new, to: old)?.sceneBreaks == [5: .added])
    }

    // MARK: Words

    private static let failures: [VersionFailure] = [
        .readOnly, .fileIsGone, .driveIsAway, .changedElsewhere, .diskIsFull, .notAllowed, .keptChanging, .notSaved("NSCocoaErrorDomain 512"),
        .damaged([]), .damaged([SectionID(UUID())]), .damaged([SectionID(UUID()), SectionID(UUID())]), .noSuchSection, .textChanged,
    ]

    @Test func everyFailureHasItsOwnWords() {
        for attempt in [VersionFailure.Attempt.saving, .looking, .bringingBack(nil), .bringingBack("Chapter 3")] {
            let words = Self.failures.map { $0.words(attempt, app: "The app") }
            #expect(Set(words.map(\.advice)).count == words.count)
            #expect(words.allSatisfy { !$0.advice.contains("NSCocoa") && !$0.title.isEmpty })
        }
    }

    @Test func anyErrorIsToldForWhatItIs() {
        for failure in Self.failures { #expect(VersionFailure(failure) == failure) }
        #expect(VersionFailure(CocoaError(.fileWriteOutOfSpace)) == .diskIsFull)
        #expect(VersionFailure(CocoaError(.fileWriteNoPermission)) == .notAllowed)
        #expect(VersionFailure(PackageError.fileIsGone) == .fileIsGone)
        guard case .notSaved(let what) = VersionFailure(CocoaError(.coderInvalidValue)) else {
            return #expect(Bool(false), "Anything else is a file that wasn't saved")
        }
        #expect(!what.isEmpty, "What went wrong is kept")
    }

    @Test func everyKindOfDifferenceHasItsOwnWords() {
        let label = ProjectDifference.Section.Label(name: "Chapter 3", title: "", full: "Chapter 3")
        let all = ProjectDifference.Section.Change.allInOrder
        let words = all.map { ProjectDifference.Section(id: SectionID(UUID()), before: label, after: label, changes: [$0]).words }
        #expect(Set(words).count == all.count && words.allSatisfy { !$0.isEmpty })
        let together = ProjectDifference.Section(id: SectionID(UUID()), before: .init(name: "Chapter 2", title: "Fog", full: "Chapter 2 · Fog"), after: label, changes: [.moved, .renamed, .text])
        #expect(together.words == "The text changed, was called “Fog”, moved, was Chapter 2")
    }
}
