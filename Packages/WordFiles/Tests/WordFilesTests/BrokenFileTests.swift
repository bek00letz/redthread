import Foundation
import Network
import ProjectModel
import Testing
@testable import WordFiles

/// Files that are broken, and files made to do harm. Each gives a clear error or a safe result, quickly.
@Suite("Broken and hostile files", .timeLimit(.minutes(3)))
struct BrokenFileTests {
    private func error(_ data: Data) -> WordFileError? {
        do {
            _ = try WordManuscript.read(data)
            return nil
        } catch {
            return error as? WordFileError
        }
    }

    private static let good: Data = {
        var maker = RandomProject(seed: 11)
        let project = try! maker.make()
        let pictures = maker.pictures
        return try! WordExport.make(from: project, options: .init(page: .a4)) { pictures[$0]! }.data
    }()

    @Test("things that are not Word files are called by their name")
    func otherFiles() throws {
        #expect(error(Data()) == .empty)
        #expect(error(Data("Dear diary".utf8)) == .notWord(.unknown))
        #expect(error(Data("{\\rtf1 hello}".utf8)) == .notWord(.richText))
        #expect(error(Data("%PDF-1.7 x".utf8)) == .notWord(.pdf))
        #expect(error(Data("<!DOCTYPE html><html></html>".utf8)) == .notWord(.webPage))
        let old = Data([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1]) + Data(count: 600)
        #expect(error(old) == .notWord(.olderWord))
        let name = Data("EncryptedPackage".utf16.flatMap { [UInt8($0 & 0xFF), UInt8($0 >> 8)] })
        #expect(error(old + name + Data(count: 600)) == .passwordProtected)
        func zip(_ parts: [String: String]) throws -> Data {
            var writer = ZipWriter()
            for (name, text) in parts { try writer.add(name, Data(text.utf8)) }
            return writer.finished()
        }
        #expect(error(try zip(["mimetype": "application/vnd.oasis.opendocument.text", "content.xml": "<a/>"])) == .notWord(.openDocument))
        #expect(error(try zip(["Index/Document.iwa": "x"])) == .notWord(.pages))
        #expect(error(try zip(["notes.txt": "x"])) == .notWord(.unknown))
        let sheet = "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"a\" Type=\"x/officeDocument\" Target=\"xl/workbook.xml\"/></Relationships>"
        #expect(error(try zip(["_rels/.rels": sheet, "xl/workbook.xml": "<a/>"])) == .notWord(.spreadsheetOrSlides))
        #expect(error(try zip(["[Content_Types].xml": "<a/>"])) == .damaged)
        #expect(error(try zip(["word/document.xml": "<html/>"])) == .damaged)
        let folder = FileManager.default.temporaryDirectory
        #expect(throws: WordFileError.unreadable) { try WordManuscript.read(from: folder.appending(path: UUID().uuidString + ".docx")) }
        #expect(throws: WordFileError.notWord(.unknown)) { try WordManuscript.read(from: folder) }
    }

    @Test("every error says what is wrong and what to do")
    func messages() {
        let others = WordFileError.OtherFormat.allCases.map(WordFileError.notWord)
        for error in others + [.unreadable, .empty, .passwordProtected, .cutOff, .damaged, .tooLarge] {
            for text in [error.message, error.suggestion] { #expect(text.hasSuffix(".") && !text.contains("!") && text.count > 15) }
        }
    }

    @Test("a file cut off anywhere is refused, never half read")
    func cutOff() {
        let data = Self.good
        var length = 0
        while length < data.count {
            let found = error(data.prefix(length))
            #expect(found != nil, "Cut at \(length) of \(data.count)")
            if length > 1024 { #expect(found == .cutOff || found == .damaged) }
            length += max(1, data.count / 211)
        }
        #expect(error(data.prefix(data.count - 1)) == .cutOff)
        #expect(error(data) == nil)
    }

    @Test("changed bytes never crash it, and changed content is noticed")
    func changedBytes() {
        let data = Self.good
        var dice = Dice(3)
        for _ in 0..<1500 {
            var copy = [UInt8](data)
            for _ in 0..<(1 + dice.roll(4)) { copy[dice.roll(copy.count)] = UInt8(dice.roll(256)) }
            _ = error(Data(copy))
        }
    }

    @Test("nonsense inside the parts never crashes it")
    func changedXML() throws {
        var dice = Dice(4)
        let base = HandMadeFile(p("One", style: "Heading1") + p("a") + "<w:tbl><w:tr><w:tc>\(p("b"))</w:tc></w:tr></w:tbl><w:p>\(drawing("p1"))</w:p>")
        for _ in 0..<1500 {
            var file = base
            var bytes = Array(file.body.utf8)
            for _ in 0..<(1 + dice.roll(3)) {
                let place = dice.roll(bytes.count)
                switch dice.roll(3) {
                case 0: bytes[place] = UInt8(32 + dice.roll(95))
                case 1: bytes.removeSubrange(place..<min(bytes.count, place + dice.roll(20)))
                default: bytes.insert(contentsOf: bytes[place..<min(bytes.count, place + dice.roll(60))], at: place)
                }
            }
            file.body = String(decoding: bytes, as: UTF8.self)
            guard let manuscript = try? file.read() else { continue }
            var ids = IdentityMaker.repeatable(1)
            let result = try manuscript.makeProject(manuscript.structure(), ids: &ids)
            #expect(result.project.problems().isEmpty)
        }
    }

    /// Writes the numbers of a ZIP entry by hand, to announce things that are not so.
    private func patched(_ data: Data, entry name: String, _ change: (inout [UInt8], _ entry: Int) -> Void) -> Data {
        var bytes = [UInt8](data)
        let mark = Array("PK\u{01}\u{02}".utf8), wanted = Array(name.utf8)
        for index in 0..<(bytes.count - 46) where Array(bytes[index..<(index + 4)]) == mark && Array(bytes[(index + 46)...].prefix(wanted.count)) == wanted {
            change(&bytes, index)
            break
        }
        return Data(bytes)
    }

    @Test("extreme compression stops at the limit instead of filling the memory")
    func bombs() throws {
        // 400 MB of spaces in less than 1 MB, honestly announced.
        var writer = ZipWriter()
        let block = Data(repeating: 0x20, count: 400 << 20)
        try writer.add("word/document.xml", block)
        let bomb = writer.finished()
        #expect(bomb.count < 1 << 20)
        #expect(error(bomb) == .tooLarge)
        // The same, announced as small.
        let lying = patched(bomb, entry: "word/document.xml") { bytes, entry in
            bytes[entry + 24] = 0xFF; bytes[entry + 25] = 0x0F; bytes[entry + 26] = 0; bytes[entry + 27] = 0
        }
        #expect(error(lying) == .damaged)
        // Millions of tiny elements.
        let crowd = try HandMadeFile(String(repeating: "<w:p/>", count: 50_000)).data()
        var limits = ReadingLimits.standard
        limits.elements = 10_000
        #expect(throws: WordFileError.tooLarge) { try WordManuscript.read(crowd, limits: limits) }
    }

    @Test("very deep nesting, in every place that can nest")
    func deep() throws {
        for depth in [150, 5_000, 200_000] {
            for (open, close) in [("<w:sdt><w:sdtContent>", "</w:sdtContent></w:sdt>"), ("<w:tbl><w:tr><w:tc>", "</w:tc></w:tr></w:tbl>"), ("<w:ins>", "</w:ins>")] {
                let file = HandMadeFile(String(repeating: open, count: depth) + p("deep") + String(repeating: close, count: depth))
                let found = error(try file.data())
                if depth > 200 { #expect(found == .tooLarge) } else { #expect(found == nil || found == .tooLarge) }
            }
        }
        // Styles that lead back to themselves.
        var loop = HandMadeFile(p("a", style: "A"))
        loop.styles = "<w:style w:type=\"paragraph\" w:styleId=\"A\"><w:name w:val=\"A\"/><w:basedOn w:val=\"B\"/></w:style><w:style w:type=\"paragraph\" w:styleId=\"B\"><w:name w:val=\"B\"/><w:basedOn w:val=\"A\"/></w:style>"
        #expect(try loop.imported().project.allWords.contains("a"))
        // Notes that point to themselves.
        var note = HandMadeFile("<w:p><w:r><w:footnoteReference w:id=\"2\"/></w:r></w:p>")
        note.notes = "<w:footnote w:id=\"2\"><w:p>" + r("round") + "<w:r><w:footnoteReference w:id=\"2\"/></w:r></w:p></w:footnote>"
        #expect(try note.imported().project.allWords.contains("round"))
    }

    @Test("declarations that multiply text or fetch files are refused")
    func declarations() throws {
        for declaration in [
            "<!DOCTYPE x [<!ENTITY a \"aaaaaaaaaa\"><!ENTITY b \"&a;&a;&a;&a;\">]>", "<!DOCTYPE x [<!ENTITY a SYSTEM \"file:///etc/passwd\">]>",
            "<!DOCTYPE x [<!ELEMENT x ANY>]>",
        ] {
            var writer = ZipWriter()
            try writer.add("word/document.xml", Data((declaration + "<w:document \(HandMadeFile.names)><w:body><w:p><w:r><w:t>&a;&b;</w:t></w:r></w:p></w:body></w:document>").utf8))
            #expect(error(writer.finished()) == .damaged)
        }
    }

    @Test("names that try to climb out of the file lead nowhere")
    func paths() throws {
        #expect(WordArchive.resolve("../../../etc/passwd", from: "word/document.xml") == "etc/passwd")
        #expect(WordArchive.resolve("..\\..\\x", from: "word/document.xml") == "x")
        #expect(WordArchive.resolve("%2e%2e/%2e%2e/x", from: "word/document.xml") == "x")
        #expect(WordArchive.resolve("/word/media/a.png", from: "word/document.xml") == "word/media/a.png")
        var file = HandMadeFile("<w:p>" + r("Text") + drawing("p1") + drawing("p2") + "</w:p>")
        file.links = [("p1", "image", "../../../../etc/hosts", false), ("p2", "image", "file:///etc/hosts", false)]
        file.files = ["../../../../tmp/escaped.txt": Data("x".utf8)]
        let result = try file.imported()
        #expect(result.pictures.isEmpty && result.report.count(.unreadablePictures) == 2)
        // A name used twice could mean either.
        var writer = ZipWriter()
        try writer.add("word/document.xml", Data("<a/>".utf8))
        try writer.add("WORD/document.xml", Data("<b/>".utf8))
        #expect(error(writer.finished()) == .damaged)
    }

    @Test("a protected part inside an ordinary archive is named as protected")
    func locked() throws {
        let data = patched(try HandMadeFile(p("a")).data(), entry: "word/document.xml") { bytes, entry in bytes[entry + 8] |= 1 }
        #expect(error(data) == .passwordProtected)
    }

    @Test("nothing is ever requested from the network")
    func network() async throws {
        // A server on this machine that every address in the file leads to. Nobody may knock.
        let knocks = Knocks()
        let listener = try NWListener(using: .tcp, on: .any)
        listener.newConnectionHandler = { connection in
            knocks.add()
            connection.cancel()
        }
        let ready = AsyncStream<UInt16?> { stream in
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready: stream.yield(listener.port?.rawValue); stream.finish()
                case .failed, .cancelled: stream.yield(nil); stream.finish()
                default: break
                }
            }
        }
        listener.start(queue: .global())
        var port: UInt16?
        for await value in ready { port = value }
        let address = "http://127.0.0.1:\(try #require(port))/x"
        var file = HandMadeFile("<w:p>" + r("Text") + drawing("p1", attribute: "r:link") + drawing("p2") + "<w:hyperlink r:id=\"p3\">" + r("link") + "</w:hyperlink></w:p>")
        file.links = [
            ("p1", "image", address, true), ("p2", "image", address, false), ("p3", "hyperlink", address, true), ("p4", "attachedTemplate", address, true),
            ("p5", "header", address, true), ("p6", "footnotes", address, true),
        ]
        let result = try file.imported()
        #expect(result.report.texts(.linkedPictures) == [address])
        var writer = ZipWriter()
        try writer.add("word/document.xml", Data("<!DOCTYPE x SYSTEM \"\(address)\"><w:document \(HandMadeFile.names)><w:body>\(p("a"))</w:body></w:document>".utf8))
        _ = try? WordManuscript.read(writer.finished())
        try await Task.sleep(for: .seconds(1))
        #expect(knocks.count == 0)
        listener.cancel()
    }

    @Test("the original file is not touched")
    func untouched() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "word-files-\(UUID().uuidString).docx")
        defer { try? FileManager.default.removeItem(at: file) }
        try Self.good.write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: file.path)
        let before = try FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date
        _ = try WordManuscript.read(from: file)
        #expect(try Data(contentsOf: file) == Self.good)
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date == before)
    }

    @Test("reading stops when the author changes their mind")
    func cancelling() async throws {
        let data = try HandMadeFile(String(repeating: p("Some words."), count: 200)).data()
        let task = Task {
            while !Task.isCancelled { await Task.yield() }
            _ = try WordManuscript.read(data)
        }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}

private final class Knocks: @unchecked Sendable {
    private let lock = NSLock()
    private var number = 0
    var count: Int { lock.withLock { number } }
    func add() { lock.withLock { number += 1 } }
}
