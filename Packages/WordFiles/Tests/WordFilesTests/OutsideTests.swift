import AppKit
import Foundation
import ProjectModel
import Testing
@testable import WordFiles

/// Exported files, judged by programs that share no code with this package.
@Suite("Other readers")
struct OutsideTests {
    static let samples: [(name: String, project: Project, pictures: [AssetName: Data])] = (0..<60).map { number in
        var maker = RandomProject(seed: UInt64(9000 + number))
        let project = try! maker.make()
        return ("sample-\(number)", project, maker.pictures)
    }

    private static func options(_ number: Int) -> WordExport.Options {
        var options = WordExport.Options(page: number.isMultiple(of: 2) ? .a4 : .letter)
        options.includesPrivateNotes = number.isMultiple(of: 3)
        options.includesSceneTitles = number.isMultiple(of: 4)
        options.includesDecisions = number.isMultiple(of: 5)
        return options
    }

    /// The words of each paragraph in the main text, for comparing with what another program reads.
    private static func lines(_ project: Project) -> [String] {
        project.inOrder.flatMap { section in
            [section.title.string] + (section.opening + section.scenes.filter { !$0.isUnwritten }.flatMap(\.blocks)).map { block in
                block.inlines.map { if case .text(let text, _) = $0 { text.string } else { "" } }.joined()
            }
        }.filter { $0.contains { !$0.isWhitespace } }
    }

    /// What the other programs have to find: the paragraphs in order, and the words of every footnote.
    private struct Expected: Encodable {
        var lines: [String]
        var notes: [String]

        init(_ project: Project) {
            lines = OutsideTests.lines(project)
            notes = []
            for section in project.inOrder { collect(section.opening + section.scenes.filter { !$0.isUnwritten }.flatMap(\.blocks)) }
        }

        private mutating func collect(_ blocks: [TextBlock], isInNote: Bool = false) {
            for block in blocks {
                if isInNote { notes.append(block.inlines.map { if case .text(let text, _) = $0 { text.string } else { "" } }.joined()) }
                for inline in block.inlines {
                    switch inline {
                    case .footnote(let note): collect(note.content, isInNote: true)
                    case .picture(let picture): collect(picture.caption, isInNote: isInNote)
                    case .text, .unknown: break
                    }
                }
            }
        }
    }

    @Test("macOS reads every word back, in order", arguments: 0..<60)
    @MainActor
    func appleReader(_ number: Int) throws {
        let (_, project, pictures) = Self.samples[number]
        let file = try WordExport.make(from: project, options: Self.options(number)) { pictures[$0]! }
        let read = try NSAttributedString(data: file.data, options: [.documentType: NSAttributedString.DocumentType.officeOpenXML], documentAttributes: nil)
        /// Letters and digits only: programs differ in how they show spaces, breaks and stand-ins for pictures.
        func letters(_ text: String) -> [Character] { text.precomposedStringWithCanonicalMapping.filter { $0.isLetter || $0.isNumber } }
        var rest = letters(read.string)[...]
        for line in Self.lines(project) {
            let wanted = letters(line)
            if wanted.isEmpty { continue }
            guard let found = rest.firstRange(of: wanted) else {
                Issue.record("“\(line)” is missing or out of place in sample \(number)")
                return
            }
            rest = rest[found.upperBound...]
        }
    }

    /// Checked in a separate job by Microsoft's own validator and by LibreOffice.
    @Test("samples for the other programs", .enabled(if: ProcessInfo.processInfo.environment["WORD_SAMPLES"]?.isEmpty == false))
    func writeSamples() throws {
        let folder = URL(filePath: ProcessInfo.processInfo.environment["WORD_SAMPLES"]!, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (number, sample) in Self.samples.enumerated() {
            let file = try WordExport.make(from: sample.project, options: Self.options(number)) { sample.pictures[$0]! }
            try file.data.write(to: folder.appending(path: sample.name + ".docx"))
            try JSONEncoder().encode(Expected(sample.project)).write(to: folder.appending(path: sample.name + ".json"))
        }
        try Self.smallBook().data.write(to: folder.appending(path: "small-book.docx"))
    }

    /// `Fixtures/saved-by-libreoffice.docx` is the small book below after LibreOffice opened it and saved it again.
    @Test("a book that LibreOffice opened and saved again comes back whole")
    func savedByLibreOffice() throws {
        let file = try #require(Bundle.module.url(forResource: "Fixtures/saved-by-libreoffice", withExtension: "docx"))
        let manuscript = try WordManuscript.read(from: file)
        var ids = IdentityMaker.repeatable(1)
        let result = try manuscript.makeProject(manuscript.structure(), ids: &ids)
        let before = Kept(try Self.smallBook().project, nil), after = Kept(result.project, nil)
        #expect(before == after, "\(before.firstDifference(from: after))")
        #expect(result.project.title == "The Salt Ferry" && result.project.author == "A. Writer")
        #expect(result.report.lines(.leftOut).isEmpty, "\(result.report.lines(.leftOut).map(\.sentence))")
    }

    /// A small invented book holding one of everything a reader would see.
    static func smallBook() throws -> (project: Project, data: Data) {
        var ids = IdentityMaker.repeatable(42)
        var project = Project(id: ids.make(), title: "The Salt Ferry", author: "A. Writer")
        let picture = TestPicture.plain(1)
        let name = AssetNames.name(of: picture, type: "png")
        func text(_ words: ExactString) -> TextBlock { TextBlock(id: ids.make(), text: words) }
        for (title, second) in [("The crossing", "Night fell."), ("The ledger", "Ильза считала чаек. שלום")] as [(ExactString, ExactString)] {
            let id = try project.addSection(role: .chapter, title: title, ids: &ids)
            let first = TextBlock(header: BlockHeader(id: ids.make()), inlines: [
                .text("It was a ", .none), .text("korv", Marks(styles: [.emphasis])),
                .footnote(Footnote(id: ids.make(), content: [text("A flat boat.")])), .text(", and it ", .none),
                .text("leaked", Marks(styles: [.strong])), .text(". See the ", .none), .text("catalogue", Marks(link: "https://example.com/doors")), .text(".", .none),
            ])
            let gull = TextBlock(header: BlockHeader(id: ids.make()), inlines: [
                .picture(Picture(id: ids.make(), asset: name, alternativeText: "A gull", caption: [text("The gull.")])),
            ])
            let verse = TextBlock(id: ids.make(), kind: .verse, text: "Three bells for the drowned,\u{2028}and one for the door.")
            let quote = TextBlock(id: ids.make(), kind: .quote, text: "Nobody owns the tide.")
            try project.setSection(ProjectSection(header: project.sections[id]!.header, scenes: [
                ProjectScene(id: ids.make(), blocks: [first, quote, verse]), ProjectScene(id: ids.make(), blocks: [text(second), gull]),
            ]))
        }
        return (project, try WordExport.make(from: project, options: .init(page: .a4)) { _ in picture }.data)
    }
}
