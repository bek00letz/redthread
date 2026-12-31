import Foundation
import ProjectModel
import ProjectSession
import Testing
@testable import WordFiles
@testable import WordOpening

@Suite("Looking a book over") @MainActor
struct ArrangementTests {
    let desk = Desk()

    private func small() throws -> Arrangement { Arrangement(try Books.read(Books.small).book(), desk) }

    @Test("every chapter and scene says why it begins there")
    func reasons() throws {
        let book = try small()
        #expect(book.reason(for: book.row("Chapter 1")) == "Styled as “heading 1”, reads like a title")
        #expect(book.reason(for: book.row("By noon the harbor was empty.")) == "A line with only “***”")
        #expect(book.reason(for: book.row("The ferry was late.")) == "Where the chapter begins")
        let lines = book.lines(of: book.row("Chapter 3"))
        #expect(lines.map(\.text) == ["Salt on the stairs.", "A letter under the door.", "The orchard in winter.", "A Smaller Heading", "The clock had stopped."])
        #expect(lines.map(\.isBefore) == [true, true, false, false, false])
        #expect(lines[3].hint?.kind == .scene && lines[3].canBeginScene && !lines[2].canBeginScene && !lines[2].canBeginChapter)
    }

    @Test("a chapter joined to the one above brings its scenes, and its title becomes theirs")
    func joinChapter() throws {
        let book = try small(), before = book.shape, words = book.everyWord
        #expect(book.joinName(book.row("Chapter 1")) == nil)
        let row = try book.join([book.row("Chapter 2")])
        #expect(row.flatMap { book.contents.item($0)?.title } == "Chapter 1")
        #expect(book.shape[0] == ["Chapter 1", "|The ferry was late./Nobody minded.", "|By noon the harbor was empty.", "Chapter 2|Salt on the stairs./A letter under the door."])
        // And once more: the words of the title go back into the text.
        try book.join([book.row("Chapter 2")])
        #expect(book.shape[0].last == "|By noon the harbor was empty./Chapter 2/Salt on the stairs./A letter under the door.")
        #expect(book.everyWord == words)
        #expect(book.undo() && book.undo() && !book.undo())
        #expect(book.shape == before && !book.isChanged)
    }

    @Test("a title only the author gave never gets into the text")
    func ownTitle() throws {
        let book = try small()
        try book.rename(book.row("By noon the harbor was empty."), to: "Anna leaves")
        try book.join([book.row("Anna leaves")])
        #expect(!book.project.sections.values.contains { $0.plainText.contains("Anna leaves") })
        let id = try #require(book.contents.zones[0].children.first?.id.section)
        #expect(book.project.sections[id]?.header.absorbedScenes.map(\.title) == [] || book.project.sections[id]?.scenes.first?.header.absorbed.map(\.title) == ["Anna leaves"])
    }

    @Test("a scene or chapter begins at any paragraph, and a heading becomes its title")
    func split() throws {
        let book = try small(), words = book.everyWord
        let scene = try book.beginScene(at: book.block("A Smaller Heading"))
        #expect(scene.flatMap { book.contents.item($0)?.title } == "A Smaller Heading")
        #expect(book.shape[2] == ["Chapter 3", "|The orchard in winter.", "A Smaller Heading|The clock had stopped."])
        let chapter = try book.becomeChapter(#require(scene))
        #expect(chapter.flatMap { book.contents.item($0)?.title } == "A Smaller Heading" && book.shape.count == 4)
        #expect(book.everyWord == words)
        let plain = try book.beginChapter(at: book.block("A letter under the door."))
        #expect(plain.flatMap { book.reason(for: $0) } == "You began it here")
        #expect(try book.firstLine(of: #require(plain)) == nil)
        #expect(book.project.problems().isEmpty)
    }

    @Test("the first line can become the title, and goes back when the chapter does")
    func firstLine() throws {
        let book = try small(), words = book.everyWord
        try book.rename(book.row("Chapter 1"), to: "")
        let row = try #require(book.rows.first)
        #expect(book.firstLine(of: row) == "The ferry was late.")
        try book.useFirstLine(of: row)
        #expect(book.shape[0][0] == "The ferry was late." && book.shape[0][1] == "|Nobody minded.")
        #expect(book.everyWord.count == words.count - 2)
    }

    @Test("what is left out stays with the project, and goes back where it was")
    func leaveOut() throws {
        let book = try small(), before = book.shape, words = book.everyWord
        let next = try book.leaveOut([book.row("Chapter 2"), book.row("By noon the harbor was empty.")])
        #expect(next.flatMap { book.contents.item($0)?.title } == "Chapter 3")
        #expect(book.shape.map { $0[0] } == ["Chapter 1", "Chapter 3"] && book.everyWord == words)
        #expect(BookSummary(book.project).title.hasPrefix("2 chapters"))
        let left = book.rows.filter(book.isLeftOut)
        #expect(left.count == 2 && book.canPutBack(left))
        try book.putBack(left)
        #expect(book.shape == before)
        #expect(book.undoName == "Put back")
    }

    @Test("a part that is taken away leaves its chapters where they are")
    func parts() throws {
        let body = p("Part One", style: "Heading1") + p("Chapter 1", style: "Heading2") + p("Early.") + p("Chapter 2", style: "Heading2") + p("Later.")
            + p("Part Two", style: "Heading1") + p("Chapter 3", style: "Heading2") + p("Latest.")
        let book = Arrangement(try Books.read(body).book(), desk), words = book.everyWord
        #expect(book.joinName(book.row("Part One")) == nil && book.joinName(book.row("Chapter 1")) == nil)
        try book.join([book.row("Part Two")])
        #expect(book.project.problems().isEmpty && book.everyWord == words)
        #expect(book.shape.map { $0[0] } == ["Part One", "Chapter 1", "Chapter 2", "Chapter 3"])
        #expect(book.undo())
        try book.leaveOut([book.row("Part Two")])
        #expect(book.shape.map { $0[0] } == ["Part One", "Chapter 1", "Chapter 2", "Chapter 3"] && book.everyWord == words)
    }

    @Test("what is offered is what can be done")
    func offers() throws {
        let book = try small()
        func titles(_ rows: Arrangement.Row...) -> [String] { book.offers(for: rows).filter(\.isEnabled).map(\.title) }
        #expect(titles(book.row("Chapter 1")) == ["Leave out"])
        #expect(titles(book.row("Chapter 2")) == ["Join with chapter above", "Leave out"])
        #expect(titles(book.row("By noon the harbor was empty.")) == ["Join with scene above", "Make it a chapter", "Leave out"])
        #expect(titles(book.row("Chapter 1"), book.row("Chapter 2")) == ["Join into one", "Leave out"])
        #expect(titles(book.row("Chapter 1"), book.row("Chapter 3")) == ["Leave out"])
        let done = try book.perform(.leaveOut, on: [book.row("Chapter 2")])
        #expect(done.words == "Chapter 2 left out" && done.row == book.row("Chapter 3"))
        #expect(titles(book.row("Chapter 2")) == ["Put back"])
        for command in Arrangement.Command.allCases {
            for row in book.rows where book.offers(for: [row]).contains(where: { $0.command == command && $0.isEnabled }) {
                _ = try book.perform(command, on: [row])
                #expect(book.undo())
            }
        }
    }

    @Test("several rows become one, and only neighbours can")
    func joinSeveral() throws {
        let book = try small()
        #expect(!book.canJoin([book.row("Chapter 1"), book.row("Chapter 3")]))
        #expect(!book.canJoin([book.row("Chapter 1"), book.row("By noon the harbor was empty.")]))
        try book.join([book.row("Chapter 1"), book.row("Chapter 2"), book.row("Chapter 3")])
        #expect(book.project.outline[.body].count == 1)
        #expect(book.undo() && book.project.outline[.body].count == 3)
    }

    @Test("answering later is the same as answering first", arguments: [true, false], 0..<8)
    func blankLines(isDense: Bool, seed: Int) throws {
        let file = try Books.read(Books.blankLines(isDense: isDense, seed: UInt64(seed)))
        #expect(file.question != nil && file.question?.suggestion == !isDense)
        for first in [true, false] {
            let book = Arrangement(try file.book(blankLinesSeparate: first), desk)
            let other = Arrangement(try file.book(blankLinesSeparate: !first), desk)
            #expect(book.asksAboutBlankLines && book.blankLinesSeparate == first)
            let own = book.shape
            try book.setBlankLines(separate: !first)
            #expect(book.shape == other.shape && book.blankLinesSeparate == !first)
            try book.setBlankLines(separate: first)
            #expect(book.shape == own && book.project.problems().isEmpty)
        }
    }

    @Test("nothing done here, and nothing written before it, ever costs a word", arguments: 0..<300)
    func neverLosesAWord(seed: Int) throws {
        var dice = Dice(UInt64(seed)), body = ""
        for index in 0..<(8 + dice.roll(30)) {
            switch dice.roll(12) {
            case 0, 1: body += p("Chapter \(Books.words(&dice, 1))", style: "Heading1")
            case 2: body += p(Books.words(&dice, 2), style: "Heading2")
            case 3: body += p("* * *")
            case 4: body += p("")
            case 5 where index == 0: body += p(Books.words(&dice, 3), style: "Title")
            case 6: body += p("Part \(dice.roll(9) + 1): \(Books.words(&dice, 1))", style: "Heading1")
            default: body += p(Books.words(&dice, 1 + dice.roll(9)))
            }
        }
        let made = try Books.read(body).book()
        // The author writes on, with nobody looking.
        var project = made.project, ids = IdentityMaker.repeatable(UInt64(seed))
        for _ in 0..<dice.roll(12) {
            let id = dice.pick(project.outline.all), length = project.sections[id]?.length ?? 1
            let place = dice.roll(length)
            try project.type(dice.chance(30) ? "\n" : " \(Books.words(&dice, 1)) ", replacing: place..<place, in: id, ids: &ids)
        }
        let book = Arrangement(project, findings: made.findings, folders: desk.folders)
        let words = book.everyWord.joined()
        func count(_ text: String) -> [Character: Int] { text.reduce(into: [:]) { $0[$1, default: 0] += 1 } }
        // A title typed into by the author is only theirs, so letters are counted, not whole words.
        var steps = 0
        for _ in 0..<40 {
            let rows = book.rows
            guard !rows.isEmpty else { break }
            let row = dice.pick(rows), several = Array(rows.drop { $0 != row }.prefix(1 + dice.roll(3)))
            let before = book.shape, roll = dice.roll(9)
            do {
                switch roll {
                case 0: if book.canJoin(several) { try book.join(several) }
                case 1: if book.canJoin([row]) { try book.join([row]) }
                case 2: if let line = book.lines(of: row).filter(\.canBeginScene).randomElement(using: &dice) { try book.beginScene(at: line.id) }
                case 3: if let line = book.lines(of: row).filter(\.canBeginChapter).randomElement(using: &dice) { try book.beginChapter(at: line.id) }
                case 4: if book.canLeaveOut(several) { try book.leaveOut(several) }
                case 5: let left = rows.filter(book.isLeftOut); if book.canPutBack(left) { try book.putBack(left) }
                case 6: if book.firstLine(of: row) != nil { try book.useFirstLine(of: row) }
                case 7: if let moves = book.moves(row) { try book.move(moves, to: dice.pick(moves.slots)) }
                default: if book.asksAboutBlankLines { try book.setBlankLines(separate: dice.chance(50)) }
                }
            } catch { Issue.record("step \(steps), kind \(roll), \(row): \(error)") }
            steps += 1
            #expect(book.project.problems().isEmpty)
            #expect(count(book.everyWord.joined()) == count(words), "after \(steps) steps, kind \(roll)")
            if dice.chance(20), book.shape != before {
                let after = book.shape
                #expect(book.undo())
                #expect(book.shape == before)
                #expect(book.redo())
                #expect(book.shape == after)
            }
        }
    }

    @Test("a long book stays quick")
    func long() throws {
        var dice = Dice(5), body = ""
        for chapter in 1...60 {
            body += p("Chapter \(chapter)", style: "Heading1")
            for scene in 0..<7 {
                if scene > 0 { body += p("***") }
                for _ in 0..<6 { body += p(Books.words(&dice, 45)) }
            }
        }
        let clock = ContinuousClock()
        var file: ReadFile?, made: NewBook?
        let reading = try clock.measure { file = try Books.read(body) }
        let making = try clock.measure { made = try file?.book() }
        let book = Arrangement(try #require(made), desk)
        #expect(book.rows.count == 480)
        let rows = book.rows
        let looking = clock.measure { for row in rows { _ = book.reason(for: row); _ = book.joinName(row) } }
        let joining = try clock.measure { for _ in 0..<20 { try book.join([book.rows[100]]); book.undo() } }
        print("reading \(reading), making \(making), 480 rows \(looking), one change and its undo \(joining / 20)")
        #expect(joining / 20 < .milliseconds(200))
    }
}
