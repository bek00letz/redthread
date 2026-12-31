import Foundation
import ProjectFile
import ProjectModel
import ProjectSession
import WordFiles

/// A file that was read, before the author decided anything. Reading takes a moment, so all of this can be made
/// away from the main thread. The file is only ever read.
public struct ReadFile: Sendable {
    /// "Do blank lines separate scenes?", with a place from the text to decide by.
    public struct Question: Hashable, Sendable {
        /// The end of the paragraph above the gap, and the beginning of the one below.
        public let above: String
        public let below: String
        /// What the app would assume.
        public let suggestion: Bool
    }

    /// The name of the file, without its ending.
    public let name: String
    /// Only where the file doesn't make it certain.
    public let question: Question?
    public let source: BookSource
    private let manuscript: WordManuscript
    private let structure: WordStructure

    public init(from file: URL) throws {
        let source = BookSource(file)
        let manuscript = source == .fountain ? try WordManuscript.readFountain(from: file) : try WordManuscript.read(from: file)
        self.init(manuscript, name: file.deletingPathExtension().lastPathComponent, source: source)
    }

    /// What Pages made of a document, compared with what it says is in it.
    /// - Parameter name: that of the Pages document.
    public init(_ copy: PagesDesk.Copy, name: String) throws {
        do {
            var manuscript = try WordManuscript.read(copy.word)
            try manuscript.check(against: copy.original)
            self.init(manuscript, name: name, source: .pages)
        } catch WordFileError.passwordProtected {
            // Pages puts the password of a document on its copies too.
            throw PagesFailure.locked
        } catch WordFileError.tooLarge {
            throw PagesFailure.tooLarge
        } catch is WordFileError {
            throw PagesFailure.badCopy
        }
    }

    public init(_ manuscript: WordManuscript, name: String, source: BookSource = .word) {
        self.name = name
        self.source = source
        self.manuscript = manuscript
        structure = manuscript.structure()
        question = structure.asksAboutBlankLines ? Self.question(structure, manuscript.paragraphs) : nil
    }

    private static func question(_ structure: WordStructure, _ paragraphs: [WordManuscript.Paragraph]) -> Question? {
        for place in structure.places where place.reasons == [.blankLine] {
            guard let above = paragraphs[..<place.paragraph].last(where: { !$0.isBlank }),
                  let below = paragraphs[place.paragraph...].first(where: { !$0.isBlank }) else { continue }
            return Question(
                above: Excerpt.end(of: above.text), below: Excerpt.beginning(of: below.text), suggestion: structure.blankLines == .sceneBreaks
            )
        }
        return nil
    }

    /// The book, divided as suggested.
    /// - Parameter blankLinesSeparate: the author's answer. Nil for what the app assumes.
    public func book(blankLinesSeparate: Bool? = nil) throws -> NewBook {
        let assumed = structure.blankLines == .sceneBreaks
        var divided = structure
        if structure.asksAboutBlankLines { divided.treatBlankLines(as: blankLinesSeparate ?? assumed ? .sceneBreaks : structure.answerNo) }
        var ids = IdentityMaker()
        // Whoever the file names is often only the owner of the Mac it was written on, so that is not taken for the author.
        let made = try manuscript.makeProject(
            divided, title: manuscript.ownTitle ?? name, author: manuscript.ownAuthor ?? "", ids: &ids
        )
        let findings = Findings(divided, made, in: manuscript, keepsBlanks: structure.asksAboutBlankLines && structure.answerNo == .keep)
        return NewBook(project: made.project, pictures: made.pictures, report: made.report, findings: findings, file: name, source: source)
    }
}

/// A book made from a file, not yet kept anywhere.
public struct NewBook: Sendable {
    public private(set) var project: Project
    public let pictures: [AssetName: Data]
    public let report: WordReport
    public let findings: Findings
    /// The name of the file it came from.
    public let file: String
    public let source: BookSource

    public var summary: BookSummary { BookSummary(project) }

    /// The same book, arranged by the author.
    public func arranged(as project: Project) -> NewBook {
        var copy = self
        copy.project = project
        return copy
    }

    /// Keeps the book and everything known about where it came from. From here on it is a project like any other.
    public func keep(in folders: WorkFolders, now: Date = .now) throws -> OpenedProject {
        var package = ProjectPackage(project: project)
        // The day has all of its words, as brought in. A day the author spent on this must not look empty.
        let day = CalendarDay(now, in: .autoupdatingCurrent)
        package.writing.count(WrittenWords(from: Project(id: project.id), to: project, on: day, broughtIn: true))
        let used = project.pictures
        for (name, data) in pictures where used.contains(name) { _ = try package.addPicture(data, fileExtension: name.fileExtension) }
        let arrival = Arrival(file: file, date: now, found: summary.title, report: report, findings: findings, source: source)
        // First, so the book is never there without the words that didn't come across.
        try arrival.write(to: folders, for: project.id)
        do {
            return try OpenedProject.keep(package, folders: folders)
        } catch {
            Arrival.forget(project.id, in: folders)
            throw error
        }
    }
}

/// A few words from the text, cut where a word ends.
enum Excerpt {
    static let length = 90

    static func beginning(of text: String) -> String {
        let line = line(text)
        guard line.count > length else { return line }
        let cut = line.prefix(length)
        return cut[..<(cut.lastIndex(of: " ") ?? cut.endIndex)] + "…"
    }

    static func end(of text: String) -> String {
        let line = line(text)
        guard line.count > length else { return line }
        let cut = line.suffix(length)
        return "…" + cut[(cut.firstIndex(of: " ").map { cut.index(after: $0) } ?? cut.startIndex)...]
    }

    private static func line(_ text: String) -> String { text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
}
