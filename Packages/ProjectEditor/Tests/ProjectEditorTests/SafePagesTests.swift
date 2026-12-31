import AppKit
import InventedText
import ProjectFile
import ProjectModel
import ProjectSession
import Testing
@testable import ProjectEditor

/// Quitting, closing and going back to the file, with one page or two and in the middle of a word. What is on a page is
/// always in the project, and the page goes on as before if the app stays.
@Suite("Pages and safety", .serialized) @MainActor
struct SafePagesTests {
    /// Which page the author writes in, and what the other one shows.
    enum Pages: CaseIterable { case one, left, right, sameLeft, sameRight }

    private func bench(_ pages: Pages) async throws -> Bench {
        let project = try InventedText.novel(), all = project.outline.all.filter { (project.sections[$0]?.length ?? 0) > 60 }
        let isSame = pages == .sameLeft || pages == .sameRight
        let bench = try Bench(
            project, section: all[0], size: NSSize(width: 1300, height: 700), beside: pages == .one ? nil : isSame ? all[0] : all[1]
        )
        if pages == .right || pages == .sameRight, let other = bench.pages.other {
            bench.window.makeFirstResponder(other.page)
            bench.pages.keyboardMoved(to: other.page)
        }
        try await bench.session.saveUnnamed()
        #expect(!bench.session.hasUnsavedChanges)
        return bench
    }

    /// What is not in the file yet when it is read again.
    enum Unsaved: CaseIterable { case nothing, composing, composingIsSaved }

    /// The project's file after something else changed it.
    private func changedOutside(_ bench: Bench, _ change: (inout Project, inout IdentityMaker) throws -> Void) throws -> ProjectPackage {
        var package = try ProjectPackage.open(try #require(bench.session.package.location)), ids = IdentityMaker()
        try change(&package.project, &ids)
        try package.save()
        return try ProjectPackage.open(try #require(package.location))
    }

    @Test("A letter being composed is safe when the app quits, and a quit that is refused leaves the page able to go on", arguments: Pages.allCases)
    func quitting(_ pages: Pages) async throws {
        let bench = try await bench(pages), session = bench.session
        bench.select(5)
        for step in ["に", "にほ"] { bench.compose(step) }
        let books = [Departure.Book(session) { try await session.saveUnnamed() }]
        #expect(await Departure.prepare(books).isEmpty)
        #expect(try ProjectPackage.open(try #require(session.package.location)).project == session.project)
        #expect(bench.text.contains("にほ"))

        // Whatever still comes in now can't be kept, so it isn't shown either.
        bench.compose("にほん")
        bench.check("composed too late")
        bench.type("late")
        bench.check("typed too late")
        bench.editor.titleView.stringValue = "Too late"
        bench.editor.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: bench.editor.titleView))
        #expect(bench.editor.titleView.stringValue == bench.current.title.string)
        #expect(!bench.text.contains("late") && bench.text.contains("にほ"))

        Departure.stay(books)
        bench.page.unmarkText()
        bench.type("on again ")
        for step in ["k", "か", "漢"] { bench.compose(step) }
        bench.page.unmarkText()
        bench.check("going on")
        #expect(bench.text.contains("にほon again 漢"))
    }

    @Test("When the file is read again in the middle of a word, both pages show the file and the next letter replaces nothing of it", arguments: Pages.allCases, Unsaved.allCases)
    func reloading(_ pages: Pages, _ unsaved: Unsaved) async throws {
        let bench = try await bench(pages), session = bench.session, id = bench.editor.section
        func changed() throws -> ProjectPackage {
            try changedOutside(bench) { try $0.type("Changed elsewhere. ", replacing: 0..<0, in: id, ids: &$1) }
        }
        bench.select(5)
        for step in ["に", "にほ"] { bench.compose(step) }
        switch unsaved {
        case .nothing:
            let fresh = try changed()
            while session.hasUnsavedChanges, session.undo() {}
            bench.check("undone while composing")
            #expect(session.reload(fresh) && session.project == fresh.project)
        case .composing:
            let fresh = try changed()
            #expect(!session.reload(fresh))
            #expect(bench.text.contains("にほ"))
            bench.check("refused")
            try await session.goBack(to: fresh, keeping: "Before going back")
            #expect(session.project == fresh.project)
        case .composingIsSaved:
            try await session.saveUnnamed()
            let fresh = try changed()
            #expect(session.reload(fresh) && session.project == fresh.project)
        }
        bench.check("read again")
        // Whatever is still being composed is exactly that, wherever it is now.
        let marked = bench.page.hasMarkedText() ? bench.page.markedRange() : NSRange(location: bench.page.selectedRange().location, length: 0)
        #expect((bench.text as NSString).substring(with: marked) == (bench.page.hasMarkedText() ? "にほ" : ""))
        let after = (bench.text as NSString).replacingCharacters(in: marked, with: "本")
        for step in ["ほ", "ほん", "本"] { bench.compose(step) }
        bench.page.unmarkText()
        bench.check("going on")
        #expect(bench.text == after)
    }

    @Test("If the very words being composed are others in the file now, the next letter doesn't replace those", arguments: Pages.allCases, ["NEW", "NEWER WORDS", "x", ""])
    func composedElsewhere(_ pages: Pages, words: String) async throws {
        let bench = try await bench(pages), session = bench.session, id = bench.editor.section
        bench.select(5)
        for step in ["に", "にほ"] { bench.compose(step) }
        try await session.saveUnnamed()
        let fresh = try changedOutside(bench) { try $0.type(words, replacing: 5..<7, in: id, ids: &$1) }
        #expect(session.reload(fresh))
        bench.check("read again")
        let text = bench.text as NSString
        for step in ["ほ", "ほん", "本"] { bench.compose(step) }
        bench.page.unmarkText()
        bench.check("going on")
        #expect(bench.text.replacingOccurrences(of: "本", with: "") == text as String)
        #expect(bench.text != text as String)
    }

    @Test("A footnote opens on the page it was pressed on, and what is composed in it is in the project whichever page is next")
    func footnotes() async throws {
        let project = try InventedText.notesAndPictures().project, id = project.outline.all[1]
        let bench = try Bench(project, section: id, size: NSSize(width: 1300, height: 700), beside: id)
        let one = bench.editor, two = try #require(bench.pages.other)
        var numbers: [Int] = []
        one.storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: one.storage.length)) { value, range, _ in
            if case .note? = (value as? PageElement)?.content { numbers.append(range.location) }
        }
        let number = try #require(numbers.first)
        #expect(one.pressNote(at: number))
        let note = try #require(one.note)
        for step in ["に", "日本"] {
            note.page.setMarkedText(step, selectedRange: NSRange(location: (step as NSString).length, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        }
        #expect(two.pressNote(at: number))
        bench.pages.keyboardMoved(to: two.page)
        #expect(bench.editor === two && two.note != nil)
        let books = [Departure.Book(bench.session) { try await bench.session.saveUnnamed() }]
        #expect(await Departure.prepare(books).isEmpty)
        let saved = try ProjectPackage.open(try #require(bench.session.package.location)).project
        #expect(saved == bench.session.project)
        #expect(saved.sections[id]?.footnote(note.note)?.note.content.map(\.plainText).joined().hasSuffix("日本") == true)
        bench.check()
    }

    /// Whether the author's own chapter is the late one, or the one beside it.
    enum Late: CaseIterable { case own, beside }

    @Test("A chapter the changed file can't give yet stays on its page with the caret in it, and the one from the file follows", arguments: Pages.allCases, Late.allCases)
    func lateChapter(_ pages: Pages, _ late: Late) async throws {
        let bench = try await bench(pages), session = bench.session, own = bench.editor.section
        let all = session.project.outline.all.filter { (session.project.sections[$0]?.length ?? 0) > 60 }
        let id = late == .own ? own : try #require(all.first { $0 != own }), writing = late == .own ? all.first { $0 != own }! : own
        for isSaved in [false, true] {
            let whole = try changedOutside(bench) { try $0.type("LATE\(isSaved) ", replacing: 0..<0, in: id, ids: &$1) }
            let url = try #require(whole.location), file = url.appending(path: "sections/\(id).json"), waiting = url.appendingPathExtension("late")
            let before = try #require(bench.session.project.sections[id]?.plainText), shown = [bench.editor, bench.pages.other].compactMap { $0?.section }
            try FileManager.default.moveItem(at: file, to: waiting)
            bench.select(7)
            #expect(session.reload(try ProjectPackage.open(url)))
            bench.check("read without it")
            #expect(bench.session.project.sections[id]?.plainText == before && !session.hasUnsavedChanges)
            #expect([bench.editor, bench.pages.other].compactMap { $0?.section } == shown)
            #expect(bench.page.selectedRange() == NSRange(location: 7, length: 0))
            if isSaved {
                try session.change("Typing") { project, ids in
                    try project.type("Meanwhile. ", replacing: 0..<0, in: writing, ids: &ids)
                    return nil
                }
                try await session.saveUnnamed()
                bench.check("saved without it")
                #expect(bench.session.project.sections[id]?.plainText == before)
                try? FileManager.default.removeItem(at: file)
            }
            try FileManager.default.moveItem(at: waiting, to: file)
            #expect(session.reload(try ProjectPackage.open(url)))
            bench.check("arrived")
            #expect(bench.session.project.sections[id]?.plainText == "LATE\(isSaved) " + before && session.package.notices.isEmpty)
            #expect([bench.editor, bench.pages.other].compactMap { $0?.section } == shown)
            bench.type("on ")
            bench.check("going on")
            try await session.saveUnnamed()
        }
    }

    @Test("When a chapter goes and comes back, the page beside shows it again, and the author's own page stays", arguments: [false, true])
    func comingBack(isSame: Bool) async throws {
        let bench = try await bench(isSame ? .sameLeft : .left), session = bench.session
        let here = bench.editor, beside = try #require(bench.pages.other), id = beside.section, whole = session.package
        beside.page.setSelectedRange(NSRange(location: 20, length: 4))
        let gone = try changedOutside(bench) { project, _ in try project.deleteSection(id) }
        #expect(session.reload(gone))
        #expect(beside.section != id && here.section != id)
        bench.check("gone")
        let place = here.section
        #expect(session.reload(whole))
        #expect(beside.section == id && beside.page.selectedRange() == NSRange(location: 20, length: 4))
        #expect(here.section == place && bench.pages.writing === here)
        bench.check("back")

        // Not once the author chose something else for that page.
        #expect(session.reload(gone))
        let chosen = session.project.outline.all[2]
        beside.show(chosen)
        #expect(session.reload(whole))
        #expect(beside.section == chosen)
    }
}
