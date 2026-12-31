import Foundation
import ProjectModel
import ProjectSession
import Testing
@testable import WordFiles
@testable import WordOpening

/// Working folders of their own for one test.
final class Desk {
    let folders: WorkFolders

    init() {
        folders = WorkFolders(
            root: FileManager.default.temporaryDirectory.appending(path: "word-opening-\(UUID().uuidString)", directoryHint: .isDirectory),
            fileExtension: "project"
        )
    }

    deinit { try? FileManager.default.removeItem(at: folders.root) }
}

/// Word files of invented text, as another app would have written them.
enum Books {
    static func read(_ body: String, name: String = "The salt road") throws -> ReadFile {
        ReadFile(try HandMadeFile(body).read(), name: name)
    }

    static func words(_ dice: inout Dice, _ count: Int) -> String {
        let some = ["harbor", "lantern", "salt", "ferry", "stairs", "letter", "winter", "orchard", "bridge", "clock", "gull", "window"]
        return (0..<count).map { _ in "\(dice.pick(some))\(dice.roll(100_000))" }.joined(separator: " ")
    }

    /// Three chapters with styled headings, scenes at stars, a table and a comment.
    static let small = p("Chapter 1", style: "Heading1") + p("The ferry was late.") + p("Nobody minded.") + p("***") + p("By noon the harbor was empty.")
        + p("Chapter 2", style: "Heading1") + p("Salt on the stairs.") + p("A letter under the door.")
        + "<w:tbl><w:tr><w:tc>\(p("Tide table for March"))</w:tc></w:tr></w:tbl>"
        + p("Chapter 3", style: "Heading1") + p("The orchard in winter.") + p("A Smaller Heading", style: "Heading2") + p("The clock had stopped.")

    /// Chapters where blank lines are the only thing that could separate scenes.
    /// - Parameter isDense: a blank line after nearly every paragraph, so they are taken for space.
    static func blankLines(isDense: Bool, seed: UInt64) -> String {
        var dice = Dice(seed), body = ""
        for chapter in 1...4 {
            body += p("Chapter \(chapter)", style: "Heading1")
            for index in 0..<12 {
                body += p(words(&dice, 4 + dice.roll(8)))
                if isDense ? index % 6 != 5 : index % 5 == 2 { body += p("") }
                if isDense, index % 5 == 1 { body += p("") }
            }
        }
        return body
    }
}

extension Arrangement {
    convenience init(_ book: NewBook, _ desk: Desk) { self.init(book.project, findings: book.findings, folders: desk.folders) }

    /// Every word in the book and beside it, in no order. Signs and the names the app makes up are not words.
    var everyWord: [String] {
        project.allWords.split(whereSeparator: { $0.isWhitespace || $0 == "\u{2028}" }).map(String.init).filter { !WordStructure.isSign($0) }.sorted()
    }

    /// The book as text, scene by scene.
    var shape: [[String]] {
        project.inOrder.map { section in
            [section.title.string] + section.scenes.map { scene in
                scene.title.string + "|" + scene.blocks.map(\.plainText).joined(separator: "/")
            }
        }
    }

    func row(_ title: String) -> Row { rows.first { contents.item($0)?.title == title } ?? .zone(.body) }
    func block(_ text: String) -> BlockID { project.sections.values.flatMap(\.blocks).first { $0.plainText == text }!.id }
}
