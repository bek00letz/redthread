import AppKit
import BookSamples
import EBook
import Foundation
import Packing
import PDFKit
import PrintedPages
import ProjectFile
import ProjectModel
import Testing
import WordFiles
@testable import PagePrinting

/// What the author keeps for themselves never leaves the project with the book: not on paper, nor in a PDF, an e-book, a
/// Fountain file or a Word file, unless a Word file is asked for it. A new place where the author can write something belongs into `Kept`.
@MainActor @Suite struct OnlyTheBookTests {
    /// A book with an invented word of its own in every place there is.
    private struct Kept {
        var book = Book("Titleword", author: "Authorword")
        /// What readers get, and what they don't.
        private(set) var given = ["titleword", "authorword"], kept: [String] = []
        private(set) var pictures: [AssetName: Data] = [:]
        private(set) var shown: Set<AssetName> = []

        /// Like no word of a file format, and never broken at the end of a line.
        private static func word(_ number: Int) -> String {
            "zq" + String(number, radix: 5).map { ["ba", "ko", "mi", "du", "fe"][Int(String($0), radix: 5)!] }.joined() + "x"
        }
        private mutating func out() -> String {
            given.append(Self.word(given.count + 1000))
            return given.last!
        }
        private mutating func own() -> ExactString {
            kept.append(Self.word(kept.count + 2000))
            return ExactString(kept.last!)
        }
        private mutating func extras() -> JSONObject {
            var extras = JSONObject()
            extras["later"] = .string(own())
            return extras
        }

        private mutating func picture(_ size: Int) -> AssetName {
            let data = Drawn.photo(size, size), name = AssetName(data: data, fileExtension: "jpg")!
            pictures[name] = data
            return name
        }

        /// A paragraph with a footnote, a picture and its caption.
        private mutating func paragraph(_ size: Int, _ word: (inout Kept) -> String) -> TextBlock {
            let name = picture(size)
            let note = Footnote(id: book.ids.make(), content: [book.block(word(&self))])
            let picture = Picture(id: book.ids.make(), asset: name, alternativeText: "", caption: [book.block(word(&self))])
            return TextBlock(header: BlockHeader(id: book.ids.make()), inlines: [
                .text(ExactString(word(&self)), .none), .footnote(note), .picture(picture),
            ])
        }

        init() throws {
            // The book itself.
            var scenes: [[TextBlock]] = []
            for size in [40, 41, 42] { scenes.append([paragraph(size) { $0.out() }]) }
            shown = Set(pictures.keys)
            let chapter = try book.add(ExactString(out()), .chapter, scenes)
            let planned = try book.project.addSection(role: .chapter, title: ExactString(out()), ids: &book.ids)

            // Beside the text.
            for id in [chapter, planned] {
                let (note, extras) = (own(), extras())
                try book.project.updateSection(id) { ($0.note, $0.extras) = (note, extras) }
            }
            let all = book.project.sections[chapter]!.scenes.map(\.id) + book.project.sections[planned]!.scenes.map(\.id)
            for id in all {
                let (title, note, extras) = (own(), own(), extras())
                try book.project.updateScene(id) { ($0.title, $0.note, $0.extras) = (title, note, extras) }
            }
            // What was said about a scene and a chapter that are now part of others.
            try book.project.joinSceneToPrevious(all[2])
            let joined = try book.add(own(), .chapter, [[book.block(out())]]), note = own()
            try book.project.updateSection(joined) { $0.note = note }
            try book.project.joinSectionToPrevious(joined, ids: &book.ids)
            for subject in [Subject.section(chapter), .scene(all[0])] {
                try book.project.setLabel(book.project.addLabel(name: own(), color: .palette("blue"), ids: &book.ids), of: subject)
            }

            // Not placed.
            let loose = try book.add(own(), .chapter, in: .unplaced, [[paragraph(43) { $0.own().string }]]), looseNote = own()
            try book.project.updateSection(loose) { $0.note = looseNote }
            try book.add(own(), .chapter, in: .unplaced, inside: loose, [[paragraph(44) { $0.own().string }]])

            // The story.
            let somebody = book.project.addItem(own(), foundAs: .person, ids: &book.ids), same = book.project.addItem(own(), ids: &book.ids)
            for id in [somebody, same] {
                let (other, note, extras) = (own(), own(), extras())
                try book.project.updateItem(id) { ($0.otherNames, $0.note, $0.extras) = ([.init(other)], note, extras) }
            }
            try book.project.joinItems(somebody, same)
            let world = book.project.addWorld(name: own(), ids: &book.ids)
            book.project.addKind(name: own(), icon: "star", color: .palette("blue"), ids: &book.ids)
            let first = book.project.sections[chapter]!.scenes[0].blocks[0].id
            book.project.addDecision(
                .fact, about: [.item(somebody)], passages: [book.project.passage(in: first, 0..<4)].compactMap(\.self), answer: own(),
                names: [own()], in: world, conclusions: [own()], ids: &book.ids
            )
            book.project.addDecision(.neverAsk, about: [.item(somebody)], answer: "tell-more", names: [own()], in: world, ids: &book.ids)
            book.project.extras["later"] = .string(own())

            // The pinboard.
            let contents: [Pin.Content] = [
                .picture(shown.first!, name: own()), .picture(picture(45), name: own()), .picture(picture(46), name: own()), .pdf(try document(), page: 1, name: own()), .note(own()),
                .clipping(own(), source: own()), .link(address: ExactString("https://\(own())"), title: own()),
                // Whoever is known goes by their own name. This one is gone.
                .card(.item(somebody)), .card(Subject(form: .item, uuid: UUID()), name: own()),
            ]
            var pins: [PinID] = []
            for (number, content) in contents.enumerated() {
                pins.append(book.project.addPin(
                    content, at: PinPlace(x: Double(number) * 100, y: 0), belongingTo: number.isMultiple(of: 2) ? [.item(somebody)] : [.scene(all[0])],
                    ids: &book.ids
                ))
            }
            // What was jotted down for a question the author was asked: about somebody, and about a hole in a scene.
            for subject in [Subject.item(somebody), .scene(all[0])] {
                book.project.addPin(.note(own()), at: PinPlace(x: 0, y: 200), belongingTo: [subject], ids: &book.ids)
            }
            try book.project.tiePins(pins[0], pins[1], label: own(), ids: &book.ids)
        }

        private mutating func document() throws -> AssetName {
            let data = NSMutableData()
            var page = CGRect(x: 0, y: 0, width: 200, height: 200)
            let context = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &page, [kCGPDFContextTitle: own().string] as CFDictionary)!
            context.beginPDFPage(nil)
            context.endPDFPage()
            context.closePDF()
            let name = AssetName(data: data as Data, fileExtension: "pdf")!
            pictures[name] = data as Data
            return name
        }
    }

    /// Everything there is to read in a file, wherever in it.
    private func words(in file: Data) throws -> String {
        let text: String
        if let pdf = PDFDocument(data: file) {
            text = (pdf.string ?? "") + "\((pdf.documentAttributes ?? [:]))" + String(decoding: file, as: UTF8.self)
        } else {
            let zip = try ZipReader(file, parts: 1000)
            text = try zip.entries.values.map { entry in
                entry.name + String(decoding: try zip.read(entry.name, limit: 10_000_000) ?? Data(), as: UTF8.self)
            }.joined()
        }
        return text.lowercased().filter { !$0.isWhitespace && $0 != "\u{AD}" }
    }

    @Test func nothingElseComesOut() async throws {
        let sample = try Kept(), project = sample.book.project
        #expect(project.problems() == [] && project.board?.pins.count == 11)
        let folder = FileManager.default.temporaryDirectory.appending(path: "OnlyTheBook-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        // All of it is there to be found.
        var package = ProjectPackage(project: project)
        try package.save(to: folder.appending(path: "Project"))
        var saved = ""
        for path in try FileManager.default.subpathsOfDirectory(atPath: folder.path) where path.hasSuffix(".json") {
            saved += try String(contentsOf: folder.appending(path: path), encoding: .utf8)
        }
        for word in sample.given + sample.kept where word != "titleword" && word != "authorword" {
            // The title inside a PDF is in the file of that.
            #expect(saved.contains(word) || sample.pictures.values.contains { (try? self.words(in: $0).contains(word)) == true }, "\(word) isn't in the project")
        }

        for file in try await files(of: project, sample, in: folder) {
            let words = try words(in: file.data)
            #expect(sample.given.filter { !words.contains($0) } == [], "\(file.name) lacks these")
            #expect(sample.kept.filter(words.contains) == [], "\(file.name) has these")
            guard !file.data.starts(with: Data("%PDF".utf8)) else { continue }
            let pictures = try ZipReader(file.data, parts: 1000).entries.keys.filter { $0.contains(/\.(jpe?g|png|pdf|tiff?)$/) }
            #expect(pictures.count == sample.shown.count, "\(file.name): \(pictures.sorted())")
        }
        // Plain text has no footnotes and no pictures with captions. It lacks those three of each, and all that is private.
        for form in [FormID.novel, .screenplay, .stagePlay] {
            var script = project
            script.form = form
            let text = FountainExport.make(from: script).text.lowercased()
            #expect(sample.given.count { !text.contains($0) } == 6)
            #expect(sample.kept.filter(text.contains) == [], "A Fountain file has these")
        }
    }

    /// Whatever a reader can see is a text that a new name reaches. So a new place in the book can't be forgotten there.
    @Test func aNewNameIsInEveryFile() async throws {
        let sample = try Kept()
        var project = sample.book.project
        let folder = FileManager.default.temporaryDirectory.appending(path: "OnlyTheBook-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        // Every word of the book is a name that becomes another one.
        func new(_ old: String) -> String { "wv" + old.dropFirst(2) }
        try project.rename(project.texts.compactMap { text in
            let words = text.text.string as NSString
            let parts = sample.given.compactMap { old -> Project.NameChange.Part? in
                Range(words.range(of: old, options: .caseInsensitive)).map { .init($0, ExactString(new(old))) }
            }
            return parts.isEmpty ? nil : .init(text.place, was: text.text, parts: parts)
        })
        for file in try await files(of: project, sample, in: folder) {
            let words = try words(in: file.data)
            #expect(sample.given.filter { !words.contains(new($0)) } == [], "\(file.name) lacks the new names of these")
            #expect(sample.given.filter(words.contains) == [], "\(file.name) still has these")
        }
    }

    /// The book as every kind of file there is. No picture is asked for that readers don't see.
    private func files(of project: Project, _ sample: Kept, in folder: URL) async throws -> [(name: String, data: Data)] {
        let asked = Asked(sample.pictures)
        var files: [(name: String, data: Data)] = []
        for (name, design) in [("PDF, manuscript", PageChoice(.manuscript, .a4).design), ("PDF, book", PageChoice(.book, .a5).design)] {
            let url = folder.appending(path: name + ".pdf")
            let pages = try await PageMaker.shared.pages(of: project, design: design, pictures: asked.picture)
            try await PageMaker.shared.write(pages, to: url)
            files.append((name, try Data(contentsOf: url)))
        }
        let paper = folder.appending(path: "Paper.pdf")
        let info = NSPrintInfo(dictionary: [.jobDisposition: NSPrintInfo.JobDisposition.save, .jobSavingURL: paper])
        let operation = try await BookPrinting(project, pictures: asked.picture, settings: info).operation()
        (operation.showsPrintPanel, operation.showsProgressPanel, operation.canSpawnSeparateThread) = (false, false, false)
        #expect(operation.run())
        files.append(("Paper", try Data(contentsOf: paper)))
        files.append(("EPUB", try EBook(project, pictures: asked.picture).data))
        #expect(asked.names == sample.shown, "On pages and in an e-book")
        asked.forget()
        files.append(("Word", try WordExport.make(from: project, picture: asked.picture).data))
        #expect(asked.names == sample.shown, "In a Word file")
        return files
    }

    /// Hands out pictures and remembers which.
    private final class Asked: @unchecked Sendable {
        private let lock = NSLock(), pictures: [AssetName: Data]
        private var given: Set<AssetName> = []
        init(_ pictures: [AssetName: Data]) { self.pictures = pictures }
        var names: Set<AssetName> { lock.withLock { given } }
        func forget() { lock.withLock { given = [] } }
        var picture: PictureReader {
            { name in
                self.lock.withLock { _ = self.given.insert(name) }
                guard let data = self.pictures[name] else { throw CocoaError(.fileNoSuchFile) }
                return data
            }
        }
    }
}
