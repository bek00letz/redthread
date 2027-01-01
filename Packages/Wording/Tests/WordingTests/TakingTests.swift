import Foundation
import InventedText
import ProjectFile
import ProjectModel
import ProjectSession
import Testing
@testable import Wording

@MainActor
@Suite("Taking a version")
struct TakingTests {
    /// A session with an invented chapter, in a folder of its own.
    private final class Desk {
        let url = FileManager.default.temporaryDirectory.appending(path: "wording-\(UUID().uuidString)", directoryHint: .isDirectory)
        deinit { try? FileManager.default.removeItem(at: url) }

        @MainActor func session(_ book: Book) throws -> ProjectSession {
            let folders = WorkFolders(root: url.appending(path: "Work", directoryHint: .isDirectory), fileExtension: "project")
            try FileManager.default.createDirectory(at: folders.root, withIntermediateDirectories: true)
            var ids = IdentityMaker(InventedText.Dice(3))
            let session = ProjectSession(try OpenedProject.new(folders: folders, language: "en", ids: &ids))
            try session.change("Start") { project, _ in
                project = book.project
                return nil
            }
            return session
        }
    }

    private func version(_ text: String, of words: String, in book: Book) throws -> WordingVersion {
        let selected = try book.select(words)
        return try #require(WordingVersion(try WordingRules.check(text, for: selected), of: selected))
    }

    @Test("One change, one undo, and it isn't writing")
    func oneUndo() throws {
        let desk = Desk(), book = try Book("The bell rang. Ysmay went down and went to the quay. Nobody came."), session = try desk.session(book)
        let taken = try version("Ysmay went down to the quay.", of: "Ysmay went down and went to the quay.", in: book), writing = session.package.writing
        let place = ProjectSession.Place(section: book.id, range: try book.place("Ysmay went down and went to the quay."))
        #expect(session.project.sections[book.id]?.plainText == book.text + "\n")
        try session.take(taken, at: place)
        #expect(session.project.sections[book.id]?.plainText == "The bell rang. Ysmay went down to the quay. Nobody came.\n")
        #expect(session.undoName == ProjectSession.wordingName && session.package.writing == writing)
        #expect(session.undo() && session.project == book.project)
    }

    @Test("Words that read otherwise by now are left alone")
    func changedMeanwhile() throws {
        let desk = Desk(), book = try Book("Ysmay went down and went to the quay."), session = try desk.session(book)
        let taken = try version("Ysmay went down to the quay.", of: "Ysmay went down and went to the quay.", in: book)
        try session.change("Typing", isWriting: true) { project, ids in
            _ = try project.rename([.init(.block(project.sections[book.id]!.blocks[0].id), was: ExactString(book.text), parts: [.init(0..<5, "Corrin")])])
            return nil
        }
        let now = session.project
        #expect(throws: EditError.textChanged) { try session.take(taken) }
        #expect(session.project == now)
    }

    @Test("Italics stay with their words, also with one that moved")
    func italics() throws {
        var book = try Book("Ysmay really did go down to the quay then.")
        try book.look("really", .emphasis)
        try version("Ysmay really went down to the quay.", of: "Ysmay really did go down to the quay then.", in: book).take(in: &book.project)
        #expect(book.text == "Ysmay really went down to the quay." && book.looking(.emphasis) == ["really"])

        var moved = try Book("Ysmay slowly went down to the quay.")
        try moved.look("slowly", .emphasis)
        try version("Ysmay went down to the quay slowly.", of: "Ysmay slowly went down to the quay.", in: moved).take(in: &moved.project)
        #expect(moved.text == "Ysmay went down to the quay slowly." && moved.looking(.emphasis) == ["slowly"])
    }

    @Test("Holes and Shift-Return lines aren't touched")
    func holes() throws {
        let text = "She wore [which coat?] and then a hat.\u{2028}It was very late."
        var book = try Book(text)
        try version("She wore [1] and a hat. ⏎ It was late.", of: text, in: book).take(in: &book.project)
        #expect(book.text == "She wore [which coat?] and a hat.\u{2028}It was late." && book.project.sections[book.id]?.blocks.count == 1)
    }

    @Test("Two paragraphs stay two, and the one that isn't changed isn't touched")
    func paragraphs() throws {
        var book = try Book("It rained and rained.", "Nobody came down.")
        let second = book.project.sections[book.id]?.blocks[1]
        try version("It rained. ¶ Nobody came down.", of: "It rained and rained.\nNobody came down.", in: book).take(in: &book.project)
        #expect(book.text == "It rained.\nNobody came down." && book.project.sections[book.id]?.blocks[1] == second)
    }

    @Test("A footnote keeps its place")
    func footnote() throws {
        var book = try Book("Ysmay went down and went to the quay."), ids = IdentityMaker(InventedText.Dice(9))
        let section = try #require(book.project.sections[book.id]), block = section.blocks[0], text = "Ysmay went down and went to the quay."
        let note = Inline.footnote(Footnote(id: FootnoteID(UUID()), content: [TextBlock(id: ids.make(), text: "An old one.")]))
        try book.project.setSection(ProjectSection(header: section.header, opening: [TextBlock(header: block.header, inlines: [
            .text(ExactString(String(text.prefix(15))), .none), note, .text(ExactString(String(text.dropFirst(15))), .none),
        ])]))
        let all = book.text, selected = try SelectedWords(0..<all.utf16.count, in: book.id, of: book.project, names: [])
        #expect(selected.text == "Ysmay went down[1] and went to the quay.")
        try #require(WordingVersion("Ysmay went down[1] to the quay.", of: selected)).take(in: &book.project)
        #expect(book.text == "Ysmay went down\u{FFFC} to the quay." && book.project.sections[book.id]?.blocks[0].inlines.contains(note) == true)
    }

    @Test("Any version comes out letter for letter, whatever was there before")
    func letterForLetter() throws {
        var dice = InventedText.Dice(11)
        let words = ["the", "boat", "went", "slowly", "and", "home", ",", ".", "down", "—"]
        for _ in 0..<400 {
            func line() -> String { (0..<Int.random(in: 1...9, using: &dice)).map { _ in words.randomElement(using: &dice)! }.joined(separator: " ") + " so" }
            let old = line(), new = line()
            var book = try Book("Then " + old + " again.")
            if let version = WordingVersion(new, of: try book.select(old)) {
                try version.take(in: &book.project)
                #expect(book.text == "Then " + new + " again.")
            } else { #expect(old == new) }
        }
    }

    private func words(_ ranges: [Range<Int>], in section: ProjectSection) -> [String] { ranges.map { (section.plainText as NSString).substring(with: NSRange($0)) } }

    @Test("Tried in its place, it reads as one sentence, and says what is new, what would go and what has nothing in its place")
    func tried() throws {
        let old = "Ysmay went down and went very slowly to the quay.", book = try Book("The bell rang. \(old) Nobody came.")
        let version = try version("Ysmay went down and crept to the old quay.", of: old, in: book), tried = try #require(version.tried(in: book.project))
        #expect(tried.section.plainText == "The bell rang. Ysmay went down and crept to the old quay. Nobody came.\n")
        #expect(tried.own == book.project.sections[book.id], "Looking at it changes nothing")
        #expect(words(tried.new, in: tried.section) == ["crept", "old"] && words(tried.going, in: tried.own) == ["went very slowly"])
        #expect(version.leftOut.isEmpty, "Other words stand there")

        let shorter = try self.version("Ysmay went down and went to the quay.", of: old, in: book), page = try #require(shorter.tried(in: book.project))
        #expect(page.new.isEmpty && words(page.going, in: page.own) == ["very slowly"] && shorter.leftOut == ["very slowly"])
        #expect(try self.version("Very slowly Ysmay went down and went to the quay.", of: old, in: book).leftOut.isEmpty, "They only stand elsewhere")
    }

    @Test("What is said about a version is all of it: without what is new and what would go, both read the same")
    func triedLetterForLetter() throws {
        var dice = InventedText.Dice(12)
        for (words, gap) in [(["the", "boat", "went", "slowly", "and", "home", ",", "down", "—"], " "), (["سفينة", "ذهبت", "ببطء", "إلى", "البيت", "،"], " "), (["船", "は", "ゆっくり", "家", "へ", "帰", "、"], "")] {
            for _ in 0..<200 {
                func line() -> String { (0..<Int.random(in: 1...9, using: &dice)).map { _ in words.randomElement(using: &dice)! }.joined(separator: gap) + gap + words[0] }
                let first = line(), second = line(), book = try Book("Zu " + first + " zu.", second + " zu.")
                let all = book.text as NSString, selected = NSRange(location: 3, length: first.utf16.count + 5 + second.utf16.count)
                #expect(all.substring(with: selected) == first + " zu.\n" + second)
                guard let words = try? SelectedWords(Range(selected)!, in: book.id, of: book.project, names: []),
                      let version = WordingVersion(line() + " zu. ¶ " + line(), of: words) else { continue }
                let tried = try #require(version.tried(in: book.project)), page = tried.section.plainText as NSString
                #expect(page.substring(to: tried.range.lowerBound) == all.substring(to: tried.ownRange.lowerBound))
                #expect(page.substring(from: tried.range.upperBound) == all.substring(from: tried.ownRange.upperBound) + "\n")
                #expect(page.substring(with: NSRange(tried.range)) == version.text)
                func rest(_ text: NSString, _ ranges: [Range<Int>]) -> String {
                    let copy = NSMutableString(string: text)
                    for range in ranges.sorted(by: { $0.lowerBound > $1.lowerBound }) { copy.deleteCharacters(in: NSRange(range)) }
                    return (copy as String).filter { !$0.isWhitespace }
                }
                #expect(rest(page, tried.new) == rest((book.text + "\n") as NSString, tried.going))
                #expect(tried.ownPosition(of: tried.range.lowerBound - 1) == tried.ownRange.lowerBound - 1 && tried.ownPosition(of: tried.range.upperBound) == tried.ownRange.upperBound)
            }
        }
    }
}
