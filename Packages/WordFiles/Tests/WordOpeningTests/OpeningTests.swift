import Foundation
import ProjectFile
import ProjectModel
import ProjectSession
import Testing
@testable import WordFiles
@testable import WordOpening

@Suite("Opening a Word file") @MainActor
struct OpeningTests {
    let desk = Desk()

    @Test("what was found, in the project's own words")
    func summary() throws {
        let book = try Books.read(Books.small).book()
        #expect(book.summary.title == "3 chapters, \(book.project.wordCount) words")
        #expect(book.summary.details == "There are also 4 scenes.")
        #expect(try Books.read(p("Only this.")).book().summary.title == "2 words, not divided into chapters")
        var ids = IdentityMaker.repeatable(1)
        var story = Project(id: ids.make(), form: .shortStory)
        try story.addSection(role: .prologue, title: "Before", ids: &ids)
        try story.addSection(role: ProjectForm.named(.shortStory).usualSection.role, title: "One", ids: &ids)
        #expect(!BookSummary(story).title.contains("chapter") || ProjectForm.named(.shortStory).usualSection.role == .chapter)
        #expect(BookSummary(story).details == "There is also 1 prologue.")
    }

    @Test("a sensible name, and nobody taken for the author")
    func name() throws {
        #expect(try Books.read(p("One.")).book().project.title == "The salt road")
        #expect(try Books.read(p("Tides", style: "Title") + p("One.")).book().project.title == "Tides")
        var file = HandMadeFile(p("One."))
        file.about = """
            <cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/">\
            <dc:title>Fax cover sheet</dc:title><dc:creator>Somebody Else</dc:creator></cp:coreProperties>
            """
        let project = try ReadFile(file.read(), name: "The salt road").book().project
        #expect(project.title == "The salt road" && project.author.isEmpty)
    }

    @Test("the question comes with a place from the text, also when nothing else is asked")
    func question() throws {
        #expect(try Books.read(Books.small).question == nil)
        let long = Array(repeating: "lantern", count: 40).joined(separator: " ")
        let question = try #require(try Books.read(p("Chapter 1", style: "Heading1") + p(long) + p("") + p("Below.") + p("More.")).question)
        #expect(question.above.hasPrefix("…lantern") && question.above.count <= Excerpt.length + 1 && question.below == "Below." && question.suggestion)
        #expect(OpeningChoice.startWriting.asks(question) && !OpeningChoice.startWriting.asks(nil) && OpeningChoice.ask.asks(nil))
    }

    @Test("a kept book is an ordinary project without a name, safe at once, with nothing counted as written")
    func keep() async throws {
        let picture = TestPicture.plain(3)
        var file = HandMadeFile(Books.small + "<w:p>\(drawing("p1"))</w:p>")
        file.files["word/media/one.png"] = picture
        file.links.append(("p1", "image", "media/one.png", false))
        let book = try ReadFile(file.read(), name: "The salt road").book()
        #expect(book.pictures.count == 1)
        let session = ProjectSession(try book.keep(in: desk.folders))
        #expect(session.project == book.project && session.isUnnamed && !session.hasUnsavedChanges && !session.isBlank)
        // The day has all of its words, as brought in and not as written.
        let day = WritingClock().today, writing = session.package.writing
        #expect(session.undoName == nil && writing.words() == WordChange(brought: book.project.wordCount) && book.project.wordCount > 0)
        #expect(writing.byDay.keys.allSatisfy { $0.days(until: day) <= 1 } && writing.byDay.count == 1)
        #expect(try session.package.picture(#require(book.pictures.keys.first)) == picture)
        #expect(desk.folders.unnamedProjects() == [book.project.id])
        await session.close()
        let again = ProjectSession(try #require(try OpenedProject.openUnnamed(book.project.id, folders: desk.folders)))
        #expect(again.project == book.project)
        // Thrown away by the author: then nothing of it stays on the Mac.
        await again.close(discarding: true)
        #expect(desk.folders.unnamedProjects().isEmpty && Arrival.of(book.project.id, in: desk.folders) == nil)
    }

    @Test("the report outlives everything around it, with all its words")
    func report() throws {
        let book = try Books.read(Books.small).book(), id = book.project.id
        _ = try book.keep(in: desk.folders)
        let arrival = try #require(Arrival.of(id, in: desk.folders))
        #expect(arrival.report == book.report && arrival.findings == book.findings && arrival.file == "The salt road")
        #expect(arrival.report.plainText.contains("Tide table for March") && arrival.report.plainText.contains("near “"))
        #expect(arrival.words.hasSuffix("1 thing didn’t come across."))
        Arrival.putAway(id, in: desk.folders)
        #expect(Arrival.of(id, in: desk.folders)?.isPutAway == true)
        try Data("nonsense".utf8).write(to: desk.folders.arrival(id).appending(path: "findings.json"))
        let left = try #require(Arrival.of(id, in: desk.folders))
        #expect(left.findings == nil && left.report == book.report)
        // Looking over still works without the reasons.
        #expect(!Arrangement(book.project, findings: nil, folders: desk.folders).rows.isEmpty)
    }

    @Test("changing the open book is one undo, saves a version first, and counts nothing as written")
    func adopt() async throws {
        let book = try Books.read(Books.small).book()
        let session = ProjectSession(try book.keep(in: desk.folders))
        let first = try #require(session.project.outline.all.first)
        try session.change("Typing", isWriting: true) { project, ids in
            try project.type("Written since. ", replacing: 0..<0, in: first, ids: &ids)
            return nil
        }
        let written = session.package.writing, before = session.project
        let copy = Arrangement(session.project, findings: Arrival.of(book.project.id, in: desk.folders)?.findings, folders: desk.folders, besides: session)
        try copy.join([copy.row("Chapter 2")])
        try copy.leaveOut([copy.row("Chapter 3")])
        #expect(session.project == before)
        try await session.adopt(copy.project, insteadOf: copy.base, name: "Change chapters and scenes", keeping: "Before changing chapters")
        #expect(session.project == copy.project && session.project.allWords.contains("Written since."))
        #expect(session.package.writing == written)
        #expect(try await session.versions().versions.map(\.name) == ["Before changing chapters"])
        #expect(session.undo() && session.project == before && session.undoName == "Typing")
        // Somebody wrote in the meantime: nothing is guessed.
        try session.change("Typing") { project, ids in
            try project.type("More. ", replacing: 0..<0, in: first, ids: &ids)
            return nil
        }
        let now = session.project
        await #expect(throws: VersionFailure.keptChanging) {
            try await session.adopt(copy.project, insteadOf: copy.base, name: "x", keeping: "y")
        }
        #expect(session.project == now)
        let words = VersionFailure.keptChanging.words(.arranging, app: "App")
        #expect(words.title == "The chapters and scenes weren’t changed" && words.advice.hasPrefix("Your book is as it was."))
    }

    @Test("files from other apps are explained by name")
    func others() throws {
        try FileManager.default.createDirectory(at: desk.folders.root, withIntermediateDirectories: true)
        func words(_ name: String, _ content: String?) throws -> Explanation {
            let url = desk.folders.root.appending(path: name)
            if let content { try Data(content.utf8).write(to: url) } else { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
            do { _ = try ReadFile(from: url) } catch { return try #require(error as? WordFileError).words(for: "Book") }
            throw CocoaError(.featureUnsupported)
        }
        #expect(try words("a.rtf", "{\\rtf1 x}").advice.contains("TextEdit"))
        #expect(try words("a.pages", nil).advice.contains("Export To"))
        #expect(try words("a.scriv", nil).advice.contains("Compile"))
        #expect(try words("a.gdoc", "{}").advice.contains("Download"))
        #expect(try words("a.txt", "hello").title == "“Book” can’t be opened")
        #expect(WordFileError(CocoaError(.fileReadCorruptFile)) == .unreadable && WordFileError(WordFileError.empty) == .empty)
    }

    @Test("reading can be stopped")
    func cancelled() async throws {
        let data = try HandMadeFile(Books.small).data()
        let task = Task.detached { () -> Bool in
            while !Task.isCancelled { await Task.yield() }
            do { _ = try WordManuscript.read(data); return false } catch { return error is CancellationError }
        }
        task.cancel()
        #expect(await task.value)
    }

    @Test("saving speaks up only about what nobody could expect to be missing")
    func surprises() throws {
        var project = try Books.read(Books.small).book().project
        let first = try #require(project.outline[.body].first?.section)
        try project.updateSection(first) { $0.note = "Private" }
        let usual = try WordExport.make(from: project) { _ in Data() }
        #expect(usual.report.count(.privateNotes) == 1 && usual.report.surprises(in: "Boat") == nil)
        #expect(WordExport.neverIncluded.contains("Not placed"))
        for sign in ["* * *", "***", "#", "⁂"] { #expect(WordStructure.isSign(sign), "It has to be understood when it is opened again") }
    }
}
