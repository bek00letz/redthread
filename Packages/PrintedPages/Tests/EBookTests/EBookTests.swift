import BookSamples
import Foundation
import ImageIO
import Packing
import PrintedPages
import ProjectModel
import Testing
@testable import EBook

/// An e-book, opened again the way another program would: only by what its files say.
struct Opened {
    let files: [String: Data], order: [String]
    let package: XMLDocument, pages: [(path: String, page: XMLDocument)]

    init(_ data: Data) throws {
        let zip = try ZipReader(data, parts: 1000)
        var files: [String: Data] = [:]
        for entry in zip.entries.values { files[entry.name] = try zip.read(entry.name, limit: 1 << 28) }
        self.files = files
        order = zip.entries.values.sorted { $0.offset < $1.offset }.map(\.name)
        // The first file isn't packed, or nobody knows what this is.
        #expect(order.first == "mimetype" && zip.entries["mimetype"]?.method == 0)
        #expect(files["mimetype"].map { String(decoding: $0, as: UTF8.self) } == "application/epub+zip")
        func open(_ path: String) throws -> XMLDocument { try XMLDocument(data: #require(files[path], "\(path)")) }
        let place = try #require(open("META-INF/container.xml").nodes(forXPath: "//*[local-name()='rootfile']/@full-path").first?.stringValue)
        #expect(place == "EPUB/book.opf")
        let package = try open(place)
        self.package = package
        pages = try package.values("//*[local-name()='itemref']/@idref").map { id in
            let path = "EPUB/" + (try #require(package.values("//*[local-name()='item'][@id='\(id)']/@href").first))
            return (path, try open(path))
        }
    }

    func text(_ path: String) -> String { String(decoding: files[path] ?? Data(), as: UTF8.self) }
    func document(_ path: String) throws -> XMLDocument { try XMLDocument(data: #require(files[path])) }
}

extension XMLDocument {
    func values(_ path: String) throws -> [String] { try nodes(forXPath: path).compactMap(\.stringValue) }
}

@Suite struct EBookTests {
    static let nowhere: PictureReader = { _ in throw CocoaError(.fileNoSuchFile) }
    /// Everything with letters. Several spaces in a row are kept as others, so they are not compared here.
    private func letters(_ words: String) -> String {
        String(String.UnicodeScalarView(words.unicodeScalars.filter {
            !$0.properties.isWhitespace && $0.properties.generalCategory != .control && $0 != "\u{FFFC}"
        }))
    }

    /// The words of a book in the order they are read: a footnote after its chapter, a caption where its picture is.
    private struct Expected {
        let form: ProjectForm
        var page = "", text = "", notes: [String] = [], numbered = 0

        mutating func add(_ blocks: [TextBlock], _ language: LanguageTag, isInNote: Bool = false, into target: WritableKeyPath<Expected, String>) {
            for (block, quotation) in zip(blocks, form.marks(around: blocks, in: language)) { add(block, language, quotation, isInNote, target) }
        }

        private mutating func add(_ block: TextBlock, _ language: LanguageTag, _ quotation: QuotationMarks?, _ isInNote: Bool, _ target: WritableKeyPath<Expected, String>) {
            let own = block.header.language ?? language
            var position = 0, plates: [Picture] = [], words = "", captions = "", closing = quotation?.after, isWritten = false
            words += quotation?.before ?? ""
            for inline in block.inlines {
                if let mark = closing, position >= quotation!.end { words += mark; closing = nil }
                switch inline {
                case .text(let text, let marks):
                    let units = Array((form.capitals(block.kind, marks.language ?? own)?.of(text.string) ?? text.string).utf16), cut = closing == nil ? units.count : min(units.count, quotation!.end - position)
                    words += String(decoding: units[..<cut], as: UTF16.self)
                    if cut < units.count { words += closing!; closing = nil }
                    words += String(decoding: units[cut...], as: UTF16.self)
                    if !text.string.allSatisfy(\.isWhitespace) { isWritten = true }
                case .footnote(let note):
                    if !isInNote { numbered += 1 }
                    let mark = isInNote ? "*" : "\(numbered)", place = notes.count
                    words += mark
                    notes.append("")
                    let kept = text
                    text = ""
                    add(note.content, own, isInNote: true, into: \.text)
                    (notes[place], text) = (mark + text, kept)
                    isWritten = true
                case .picture(let picture):
                    if [.fullPage, .spread].contains(picture.placement), (try? RandomBook.picture(picture.asset)) != nil { plates.append(picture) } else {
                        if isWritten { self[keyPath: target] += words; words = "" }
                        captions = ""
                        add(picture, own, &captions)
                        self[keyPath: target] += captions
                    }
                case .unknown: break
                }
                position += inline.length
            }
            self[keyPath: target] += words + (closing ?? "")
            for picture in plates {
                captions = ""
                add(picture, own, &captions)
                self[keyPath: target] += captions
            }
        }

        /// Its caption, and then those of pictures inside that.
        private mutating func add(_ picture: Picture, _ language: LanguageTag, _ result: inout String) {
            var inner = ""
            for block in picture.caption {
                let own = block.header.language ?? language
                for inline in block.inlines {
                    switch inline {
                    case .text(let text, let marks): result += form.capitals(block.kind, marks.language ?? own)?.of(text.string) ?? text.string
                    case .footnote(let note):
                        let place = notes.count, kept = text
                        result += "*"
                        notes.append("")
                        text = ""
                        add(note.content, own, isInNote: true, into: \.text)
                        (notes[place], text) = ("*" + text, kept)
                    case .picture(let other): add(other, own, &inner)
                    case .unknown: break
                    }
                }
            }
            result += inner
        }
    }

    @Test(arguments: ProjectForm.all.map(\.id)) func everyWordComesBackInOrder(_ form: FormID) throws {
        for seed in 0..<40 {
            var maker = RandomBook(seed: UInt64(seed))
            let project = try maker.make(form), book = try Opened(EBook(project, pictures: RandomBook.picture).data)
            var report = PageReport(), numbered = 0
            let contents = BookContents(project, report: &report)
            #expect(book.pages.count == max(1, contents.sections.count + (contents.needsTitlePage ? 1 : 0)), "seed \(seed)")
            if contents.needsTitlePage {
                #expect(letters(try #require(book.pages.first?.page.rootElement()?.elements(forName: "body").first?.stringValue)) == letters(contents.title + contents.author))
            }
            for (section, (path, page)) in zip(contents.sections, book.pages.suffix(contents.sections.count)) {
                var expected = Expected(form: ProjectForm.named(form))
                expected.numbered = numbered
                expected.page = (section.name ?? "") + section.title
                expected.add(section.opening, section.language, into: \.page)
                for (index, scene) in section.scenes.enumerated() {
                    if let name = section.sceneNames[index] { expected.page += name } else if index > 0 { expected.page += "*" }
                    expected.add(scene.blocks, section.language, into: \.page)
                }
                numbered = expected.numbered
                let read = letters(try #require(page.rootElement()?.elements(forName: "body").first?.stringValue))
                let wanted = letters(expected.page + expected.notes.joined())
                #expect(read == wanted, "seed \(seed), \(path): differs after “\(read.commonPrefix(with: wanted).suffix(30))”")
            }
        }
    }

    /// What `epubcheck` looks at first. It looks at far more, on GitHub.
    /// The names stand in capitals and the asides in brackets, as on paper, and each scene says its number.
    @Test func aPlayIsAPlay() throws {
        var book = Book("", author: "", form: .stagePlay)
        try book.add("", .act, [[book.block("A kitchen.", .sceneHeading), book.block("Ansgar", .cue), book.block("quietly", .parenthetical), book.block("Stand.", .dialogue)], [book.block("A pier.", .sceneHeading)]])
        let made = try EBook(book.project, pictures: RandomBook.picture), opened = try Opened(made.data)
        let body = try #require(opened.pages.first?.page.rootElement()?.elements(forName: "body").first?.stringValue)
        #expect(body.split(whereSeparator: \.isNewline).joined() == "Act 1Scene 1A kitchen.ANSGAR(quietly)Stand.Scene 2A pier.")
        #expect(made.report.lines.isEmpty)
    }

    /// Set like the rest of the book, and nothing in the list of contents says that it is there.
    @Test func aNovelCanHaveAPageOfScript() throws {
        var book = Book("", author: "")
        try book.add("Two reels", .chapter, [[
            book.block("She wrote it down.", .paragraph), book.block("int. kitchen", .sceneHeading), book.block("Rain.", .action), book.block("Jonas", .cue),
            book.block("gently", .parenthetical), book.block("I did.", .dialogue), book.block("She read it twice.", .paragraph),
        ]])
        let made = try EBook(book.project, pictures: RandomBook.picture), opened = try Opened(made.data)
        let page = try #require(opened.pages.first?.page), body = try #require(page.rootElement()?.elements(forName: "body").first?.stringValue)
        #expect(body.split(whereSeparator: \.isNewline).joined() == "Chapter 1Two reelsShe wrote it down.INT. KITCHENRain.JONAS(gently)I did.She read it twice.")
        #expect(try page.values("//*[local-name()='p']/@class").map { $0.prefix { $0 != " " } } == ["paragraph", "scene-heading", "action", "cue", "parenthetical", "dialogue", "paragraph"])
        #expect(made.report.lines.isEmpty)
    }

    @Test func everythingLeadsSomewhere() throws {
        for seed in 100..<160 {
            var maker = RandomBook(seed: UInt64(seed))
            let book = try Opened(EBook(maker.make(.novel), pictures: RandomBook.picture).data)
            let listed = try book.package.values("//*[local-name()='item']/@href").map { "EPUB/" + $0 }
            #expect(Set(listed).count == listed.count && Set(listed + ["mimetype", "META-INF/container.xml", "EPUB/book.opf"]) == Set(book.files.keys), "seed \(seed)")
            let contents = try book.document("EPUB/contents.xhtml").values("//*[local-name()='nav'][1]//*[local-name()='a']/@href")
            #expect(!contents.isEmpty && Set(contents.map { "EPUB/" + $0 }).isSubset(of: book.pages.map(\.path)))
            #expect(try book.document("EPUB/contents.ncx").values("//*[local-name()='content']/@src") == contents, "seed \(seed)")
            for (path, page) in book.pages {
                let ids = try page.values("//@id")
                #expect(Set(ids).count == ids.count, "seed \(seed), \(path)")
                for address in try page.values("//*[local-name()='a']/@href") {
                    #expect(address.hasPrefix("#") ? ids.contains(String(address.dropFirst())) : address == "https://example.com/doors", "seed \(seed), \(path)")
                }
                for name in try page.values("//*[local-name()='aside']/@id") {
                    #expect(try page.values("//*[local-name()='a'][@role='doc-noteref']/@href").count { $0 == "#" + name } == 1)
                    #expect(try page.values("//*[@id='\(name)']//*[@role='doc-backlink']/@href").first == "#" + name.replacing("note", with: "ref"))
                }
                for picture in try page.values("//*[local-name()='img']/@src") { #expect(book.files["EPUB/" + picture.dropFirst(3)] != nil) }
                // One link inside another is no link.
                #expect(try page.nodes(forXPath: "//*[local-name()='a'][ancestor::*[local-name()='a']]").isEmpty)
            }
        }
    }

    // MARK: How it looks

    private func page(_ change: (inout Book) throws -> Void) throws -> (text: String, book: Opened, report: PageReport) {
        var book = Book()
        try change(&book)
        let made = try EBook(book.project, on: Date(timeIntervalSince1970: 0), pictures: Self.nowhere), opened = try Opened(made.data)
        return (opened.text(try #require(opened.pages.last).path), opened, made.report)
    }

    /// The same as in a printed book.
    @Test func firstLinesAreSetInAsOnPaper() throws {
        let text = try page { book in
            let blocks = [book.block("One"), book.block("Two"), book.block("Said", .quote), book.block("Said on", .quote), book.block("Three"), book.block("Head", .heading), book.block("Four")]
            try book.add("Low water", .chapter, [blocks, [book.block("Five"), book.block("Six")]])
        }.text
        for line in [
            "<h1 id=\"title\"><span class=\"name\">Chapter 1</span> <span class=\"title\">Low water</span></h1>", "<p class=\"paragraph\">One</p>",
            "<p class=\"paragraph in\">Two</p>\n<blockquote>\n<p class=\"quote above5\">“Said</p>\n<p class=\"quote in\">“Said on”</p>\n</blockquote>",
            "<p class=\"paragraph in above5\">Three</p>", "<h2 class=\"heading above10\">Head</h2>", "<p class=\"paragraph above5\">Four</p>",
            "<div class=\"break\" role=\"separator\">*</div>\n<p class=\"paragraph\">Five</p>\n<p class=\"paragraph in\">Six</p>",
        ] { #expect(text.contains(line), "\(line)\n\(text)") }
    }

    /// ⇧Return is no new paragraph, so it isn't one in an e-book either.
    @Test func aLineIsNoParagraph() throws {
        let text = try page { try $0.add("Low water", "One.", "The door was shut.\u{2028}She knocked twice.", "Nobody came.") }.text
        #expect(text.contains("<p class=\"paragraph in\">The door was shut.<br/>She knocked twice.</p>\n<p class=\"paragraph in\">Nobody came.</p>"), "\(text)")
    }

    @Test func wordsKeepTheirLooks() throws {
        let (text, _, report) = try page { book in
            func run(_ words: String, _ styles: Set<InlineStyle> = [], language: LanguageTag? = nil, link: ExactString? = nil) -> Inline {
                .text(ExactString(words), Marks(styles: styles, language: language, link: link))
            }
            let note = Footnote(id: book.ids.make(), content: [book.block("A flat boat.")])
            let verse = book.block("Three bells,\u{2028}  one door.", .verse)
            let block = TextBlock(header: BlockHeader(id: book.ids.make()), inlines: [
                run("A "), run("korv", [.emphasis, .strong]), .footnote(note), run("  leaked & "), run("чайка", language: "ru"), run(", see "),
                run("the ", link: "https://example.com/a?b=1&c=2"), run("list", [.emphasis], link: "https://example.com/a?b=1&c=2"), run(" or "), run("not", link: "shed:4"),
            ])
            try book.add("Low water", .chapter, [[block, verse, book.block("שלום")]])
        }
        for line in [
            "A <strong><em>korv</em></strong><sup><a id=\"ref1\" href=\"#note1\" epub:type=\"noteref\" role=\"doc-noteref\">1</a></sup>\u{A0} leaked &amp; ",
            "<span lang=\"ru\" xml:lang=\"ru\">чайка</span>, see <a href=\"https://example.com/a?b=1&amp;c=2\">the <em>list</em></a> or not</p>",
            "<aside id=\"note1\" epub:type=\"footnote\" role=\"doc-footnote\">\n<p class=\"paragraph\"><a href=\"#ref1\" epub:type=\"backlink\" role=\"doc-backlink\">1</a>\u{2002}A flat boat.</p>",
            "<p class=\"verse above5\">Three bells,</p>\n<p class=\"verse\">\u{A0}\u{A0}one door.</p>", " dir=\"rtl\">שלום</p>",
        ] { #expect(text.contains(line), "\(line)\n\(text)") }
        #expect(report.lines.map(\.sentence) == ["One link leads nowhere, because its address isn’t one of the web. Its words are there."])
    }

    /// Whoever reads decides about the font, the size and the colours.
    @Test func theLookIsLeftToTheReader() throws {
        let style = EBookStyle(.book(.a5), .named(.novel)).sheet
        for word in ["font-family", "@font-face", "color", "background", "px", "pt;", "pt }", "justify"] { #expect(!style.contains(word), "\(word)\n\(style)") }
        #expect(style.contains(".paragraph.in { text-indent: 1.42em }"))
        #expect(style.contains(".epigraph[dir=\"rtl\"] { margin-left: 0%; margin-right: 19%; text-align: right }"))
    }

    @Test func theSourceOfAMottoStandsApart() throws {
        var book = Book()
        try book.add("", .epigraph, in: .front, [[book.block("Nobody owns the tide.", .epigraph), book.block("Saying from Marrow End")]])
        let zip = try ZipReader(EBook(book.project) { _ in throw CocoaError(.fileNoSuchFile) }.data, parts: 1000)
        let all = try zip.entries.values.map { String(decoding: try zip.read($0.name, limit: 1_000_000) ?? Data(), as: UTF8.self) }.joined()
        // Whom a quotation is from is no part of the quotation.
        #expect(all.contains("Nobody owns the tide.</p>\n</blockquote>\n<p class=\"source above5\">Saying from Marrow End</p>"), "\(all)")
        #expect(all.contains(".source.above5 {"))
    }

    // MARK: What it says about itself

    @Test func contentsFollowTheBook() throws {
        var book = Book()
        try book.add("", .dedication, in: .front, [[book.block("For nobody")]])
        try book.add("", .foreword, in: .front, [[book.block("Before")]])
        let part = try book.add("The shore", .part, [])
        try book.add("Low water", .chapter, inside: part, [[book.block("One")]])
        try book.add("", .chapter, [[book.block("Two")]])
        try book.add("Aside", .loose, in: .unplaced, [[book.block("Stays home")]])
        try book.add("Thanks", .acknowledgements, in: .back, [[book.block("To all")]])
        let made = try Opened(EBook(book.project, pictures: Self.nowhere).data), contents = try made.document("EPUB/contents.xhtml")
        #expect(try contents.values("//*[@role='doc-toc']//*[local-name()='a']") == ["Foreword", "The shore", "Low water", "Chapter 2", "Thanks"])
        #expect(try contents.values("//*[@role='doc-toc']/*/*/*[local-name()='ol']//*[local-name()='a']") == ["Low water"])
        #expect(try contents.values("//*[@hidden]//@href") == ["text/4.xhtml"])
        #expect(try made.pages.map { try $0.page.values("//*[local-name()='body']/@*[local-name()='type']").first } == ["frontmatter", "frontmatter", "frontmatter", "bodymatter", "bodymatter", "bodymatter", "backmatter"])
        #expect(!made.pages.contains { $0.page.xmlString.contains("Stays home") })
    }

    @Test func theSameBookIsTheSame() throws {
        var book = Book(language: "he")
        try book.add("One", "Words.")
        let day = Date(timeIntervalSince1970: 1_800_000_000), first = try EBook(book.project, on: day, pictures: Self.nowhere).data
        #expect(try EBook(book.project, on: day.addingTimeInterval(60), pictures: Self.nowhere).data == first)
        let about = try Opened(first).package
        #expect(try about.values("//*[local-name()='identifier']") == ["urn:uuid:" + book.project.id.uuid.uuidString.lowercased()])
        #expect(try about.values("//*[local-name()='title' or local-name()='creator' or local-name()='language']") == ["The salt road", "A. Writer", "he"])
        #expect(try about.values("//*[@property='dcterms:modified']") == ["2027-01-15T00:00:00Z"])
        #expect(try about.values("//@page-progression-direction") == ["rtl"])
        try book.add("Two", "More.")
        let later = try Opened(EBook(book.project, on: day.addingTimeInterval(90_000), pictures: Self.nowhere).data).package
        #expect(try later.values("//*[local-name()='identifier']") == about.values("//*[local-name()='identifier']"))
    }

    @Test func anEmptyProjectIsStillABook() throws {
        let made = try Opened(EBook(Project(id: Book().project.id, language: "not a language"), pictures: Self.nowhere).data)
        #expect(made.pages.count == 1)
        #expect(try made.package.values("//*[local-name()='title' or local-name()='language']") == ["Untitled", "und"])
    }

    // MARK: Pictures

    @Test func aPhotoSaysOnlyWhatItShows() throws {
        var book = Book()
        let photo = Drawn.photo(3000, 1000, turned: true), drawing = Drawn.png(300, 300), gone = AssetName(data: Data("gone".utf8), fileExtension: "png")!
        let first = AssetName(data: photo, fileExtension: "jpg")!, second = AssetName(data: drawing, fileExtension: "png")!
        func picture(_ name: AssetName, _ placement: PicturePlacement) -> TextBlock {
            TextBlock(header: BlockHeader(id: book.ids.make()), inlines: [
                .text("Before", .none), .picture(Picture(id: book.ids.make(), asset: name, placement: placement, alternativeText: "A \"gull\"", caption: [book.block("The gull")])), .text("After", .none),
            ])
        }
        let blocks = [picture(first, .inText), picture(first, .fullPage), picture(second, .ornament), picture(gone, .inText)]
        try book.add("One", .chapter, [blocks])
        let made = try EBook(book.project) { name in
            if name == gone { throw CocoaError(.fileNoSuchFile) }
            return name == first ? photo : drawing
        }
        let opened = try Opened(made.data), text = opened.text(opened.pages[1].path)
        #expect(made.report.losses == "One picture isn’t in the e-book, because its file is missing or damaged.")
        #expect(opened.files.keys.filter { $0.contains("pictures") }.sorted() == ["EPUB/pictures/1.jpg", "EPUB/pictures/2.png"])
        for line in [
            "Before</p>\n<figure class=\"picture\">\n<img src=\"../pictures/1.jpg\" alt=\"A &quot;gull&quot;\" style=\"width: ",
            "<figcaption>\n<p class=\"caption\">The gull</p>\n</figcaption>\n</figure>\n<p class=\"paragraph\">After</p>",
            "BeforeAfter</p>\n<figure class=\"picture plate\">\n<img src=\"../pictures/1.jpg\" alt=\"A &quot;gull&quot;\"/>",
            "Before</p>\n<div class=\"picture\">\n<p class=\"caption\">The gull</p>\n</div>",
        ] { #expect(text.contains(line), "\(line)\n\(text)") }
        let data = try #require(opened.files["EPUB/pictures/1.jpg"]), source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let facts = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect(facts[kCGImagePropertyGPSDictionary] == nil && data.range(of: Data("SECRETPLACE".utf8)) == nil)
        // Upright, and no larger than anybody can see.
        #expect(facts[kCGImagePropertyPixelWidth] as? Int == 800 && facts[kCGImagePropertyPixelHeight] as? Int == 2400)
    }

    // MARK: The file

    @Test func aFileIsReplacedOnlyByAWholeOne() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).epub")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("before".utf8).write(to: url)
        var book = Book()
        try book.add("One", "Words.")
        let project = book.project, stopped = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            _ = try await PageMaker.shared.writeEBook(of: project, pictures: Self.nowhere, to: url)
        }
        await #expect(throws: CancellationError.self) { try await stopped.value }
        #expect(try Data(contentsOf: url) == Data("before".utf8))
        #expect(try await PageMaker.shared.writeEBook(of: project, pictures: Self.nowhere, to: url).losses == nil)
        #expect(try Opened(Data(contentsOf: url)).pages.count == 2)
        // Nothing about whose Mac this is. A short name can be part of a word.
        for text in try Opened(Data(contentsOf: url)).files.values.map({ String(decoding: $0, as: UTF8.self) }) {
            let words = Set(text.split { !$0.isLetter && !$0.isNumber }.map(String.init))
            #expect(!words.contains(NSUserName()) && !text.contains(NSFullUserName()) && !text.contains(NSHomeDirectory()))
            #expect(!text.contains(ProcessInfo.processInfo.hostName))
        }
    }

    /// Judged on GitHub by the program every shop uses.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["EBOOK_SAMPLES"]?.isEmpty == false)) func samplesForTheOtherProgram() throws {
        let folder = URL(filePath: ProcessInfo.processInfo.environment["EBOOK_SAMPLES"]!, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let forms = ProjectForm.all.map(\.id)
        for seed in 0..<60 {
            var maker = RandomBook(seed: UInt64(9000 + seed))
            try EBook(maker.make(forms[seed % forms.count]), pictures: RandomBook.picture).data.write(to: folder.appending(path: "sample-\(seed).epub"))
        }
        try EBook(Project(id: Book().project.id), pictures: Self.nowhere).data.write(to: folder.appending(path: "empty.epub"))
        try Self.smallBook().write(to: folder.appending(path: "small-book.epub"))
    }

    /// One of everything a reader would see.
    private static func smallBook() throws -> Data {
        var book = Book("The Salt Ferry"), dice = Dice(5)
        let photo = Drawn.photo(1200, 700), name = AssetName(data: photo, fileExtension: "jpg")!
        func long() -> TextBlock { book.block(Filler.sentence(&dice, 25 + dice.roll(40))) }
        func picture(_ placement: PicturePlacement) -> Inline {
            .picture(Picture(id: book.ids.make(), asset: name, placement: placement, alternativeText: "A buoy in the fog", caption: placement == .ornament ? [] : [book.block("The buoy off Saint Orrin.")]))
        }
        try book.add("", .dedication, in: .front, [[book.block("For the ferryman")]])
        try book.add("", .epigraph, in: .front, [[book.block("Nobody owns the tide.", .epigraph), book.block("Saying from Marrow End")]])
        for title in ["The crossing", "The ledger"] {
            let note = Footnote(id: book.ids.make(), content: [book.block("A flat boat. Ilse has never seen one float.")])
            let noted = TextBlock(header: BlockHeader(id: book.ids.make()), inlines: [
                .text("It was a ", .none), .text("korv", Marks(styles: [.emphasis])), .footnote(note), .text(", and it ", .none), .text("leaked", Marks(styles: [.strong])), .text(".", .none),
            ])
            let first = [
                long(), noted, long(), book.block("Nobody owns the tide. It only comes to visit.", .quote), long(),
                book.block("Three bells for the drowned,\u{2028}and one for the door that nobody ever thought of closing.", .verse),
                TextBlock(header: BlockHeader(id: book.ids.make()), inlines: [picture(.inText)]), long(), book.block("Dear Ilse, the lamp is out.", .letter), long(),
            ]
            let ornament = TextBlock(header: BlockHeader(id: book.ids.make()), inlines: [picture(.ornament)])
            try book.add(ExactString(title), .chapter, [first, [long(), book.block("What was in the shed", .heading), long(), ornament, long()]])
        }
        return try EBook(book.project) { _ in photo }.data
    }

    /// A note, a caption and everything inside them say the language of what is right around them.
    @Test func everyNestedTextNamesItsLanguage() throws {
        let made = try EBook(Book.withNestedNotes().project, pictures: RandomBook.picture), opened = try Opened(made.data)
        for words in Book.nested {
            let capitals = words.uppercased(with: Book.turkish)
            let languages = try opened.pages.flatMap { try $0.page.values("//text()[contains(., '\(capitals)')]/ancestor::*[@*[name()='xml:lang']][1]/@*[name()='xml:lang']") }
            #expect(languages == ["tr"], "\(words)")
        }
        for seed in 700..<740 {
            var maker = RandomBook(seed: UInt64(seed))
            let project = try maker.make(.novel), day = Date(timeIntervalSince1970: 0)
            let taken = try EBook(project, on: day, pictures: RandomBook.picture), named = try EBook(project.namingLanguages(), on: day, pictures: RandomBook.picture)
            #expect(taken.data == named.data, "seed \(seed)")
        }
    }
}
