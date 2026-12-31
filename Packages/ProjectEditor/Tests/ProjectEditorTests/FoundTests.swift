import AppKit
import InventedText
import ProjectModel
import ProjectSession
import Testing
@testable import ProjectEditor

@MainActor
@Suite("What was found, on the page")
struct FoundTests {
    let bench: Bench
    let result: FindResult

    init() async throws {
        let project = try InventedText.tides().project
        bench = try Bench(project, section: project.outline[.body][0].section)
        result = try #require(await BookFinder().find(FindQuery("tide"), in: bench.session.project))
    }

    private var marked: [String] { bench.editor.foundMarks.words.map { (bench.page.string as NSString).substring(with: NSRange($0.range)) } }

    @Test func marksTheRightWords() {
        bench.editor.showFound(result.matches, current: result.matches[2].id)
        #expect(marked == ["Tide", "tide", "\u{FFFC}", "tide", "tide", "tide", "tide", "TIDE"])
        #expect(bench.editor.foundMarks.words.map(\.isCurrent) == [false, true, false, false, false, false, false, false])
        #expect(bench.editor.foundMarks.title.isEmpty)
        // Its one word is in two styles, and still one frame.
        #expect(bench.page.frames(of: bench.editor.foundMarks.words[1].range, bench.editor.look).count == 1)
        bench.check()
        bench.editor.showFound([], current: nil)
        #expect(bench.editor.foundMarks.isEmpty)
    }

    @Test func goesAlongWhileWriting() throws {
        bench.editor.showFound(result.matches, current: nil)
        bench.select(0)
        bench.type("At first light. ")
        #expect(marked.first == "Tide" && marked.count == 8)
        bench.select(bench.editor.foundMarks.words[0].range.upperBound)
        bench.type("s")
        #expect(marked.first == "Tide" && marked.count == 8, "Words beside it change nothing")
        bench.select(bench.editor.foundMarks.words[0].range.lowerBound + 2)
        bench.type("x")
        #expect(marked.count == 7, "Something else is written there now")
        bench.session.undo()
        bench.check()
        // A bigger page is drawn anew, and the words are still where they are.
        bench.editor.textSize = 22
        #expect(marked.allSatisfy { ["tide", "\u{FFFC}"].contains($0.lowercased()) })
    }

    /// Drawing the whole page again after every pause would make it stutter.
    @Test func drawsAgainOnlyWhatChanged() throws {
        bench.editor.showFound(result.matches, current: nil)
        let before = bench.editor.foundMarks
        #expect(before.changes(since: before).isEmpty)
        #expect(before.changes(since: FoundMarks()) == before.words.map(\.range) && FoundMarks().changes(since: before).count == 8)
        let third = try #require(result.matches.first { $0.text.kind == .words && $0.text.section == bench.editor.section })
        bench.editor.showFound(result.matches, current: third.id)
        #expect(Set(bench.editor.foundMarks.changes(since: before)).count == 1, "Only the one that is current now")
    }

    @Test func goesToEveryPlace() throws {
        for match in result.matches {
            bench.editor.go(to: match)
            #expect(bench.editor.section == match.text.section)
            let selected = (bench.page.string as NSString).substring(with: bench.page.selectedRange())
            switch match.text.kind {
            case .words: #expect(selected.lowercased() == "tide")
            case .footnote, .caption: #expect(selected == "\u{FFFC}")
            case .title, .sceneTitle: break
            }
            let place = bench.page.frame(of: bench.page.selectedRange().location)
            if match.text.isOnPage, match.text.kind != .title { #expect(bench.page.visibleRect.contains(place)) }
        }
        bench.check()
    }

    /// A search selects what it found, as everywhere on the Mac. The author didn't, so it isn't selected when they come back.
    @Test func whatWasFoundIsNotSelectedLater() throws {
        let match = try #require(result.matches.first { $0.text.kind == .words })
        bench.editor.go(to: match)
        let end = bench.page.selectedRange().upperBound
        #expect(bench.page.selectedRange().length > 0)
        bench.editor.show(try #require(bench.session.project.outline.all.first { $0 != match.text.section && bench.session.project.sections[$0] != nil }))
        bench.editor.show(match.text.section)
        #expect(bench.page.selectedRange() == NSRange(location: end, length: 0))
    }

    @Test func theTitleIsMarkedWhereItsWordsAre() throws {
        let match = try #require(result.matches.first { $0.text.kind == .title })
        bench.editor.go(to: match)
        bench.editor.showFound(result.matches, current: match.id)
        let mark = try #require(bench.editor.foundInTitle.first)
        #expect(mark.isCurrent && bench.editor.titleView.frame.insetBy(dx: -4, dy: -4).contains(mark.frame))
        #expect(mark.frame.minX > bench.editor.titleView.frame.minX + 20, "After “High”")
        bench.editor.enter(match)
        #expect(bench.editor.titleView.currentEditor()?.selectedRange == NSRange(match.range))
    }
}
