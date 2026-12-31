import Foundation
import Packing
import PrintedPages
import ProjectModel

/// What an e-book says about itself: what it is called, which files it has, in which order they are read, and its contents.
struct EBookPackage {
    static let folder = "EPUB"
    static let container = """
        <?xml version="1.0" encoding="UTF-8"?>
        <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles>\
        <rootfile full-path="\(folder)/book.opf" media-type="application/oebps-package+xml"/></rootfiles></container>
        """

    let id: ProjectID, author: String, language: LanguageTag, day: Date
    private(set) var title: String
    var pictures: [(path: String, type: String)] = []
    /// Every picture has a description, for whoever can't see it.
    var describesPictures = true
    private var pages: [String] = []
    private var chapters: [(name: String, depth: Int, page: String)] = []
    /// Where the book itself begins, after what stands in front of it.
    private var start: String?

    init(id: ProjectID, title: String, author: String, language: LanguageTag, day: Date) {
        (self.id, self.title, self.author, self.language, self.day) = (id, Markup.line(title), Markup.line(author), language, day)
        // A book has to be called something.
        if self.title.isEmpty { self.title = "Untitled" }
    }

    var isEmpty: Bool { pages.isEmpty }

    /// - Returns: where the page has its place.
    mutating func add(_ entry: (name: String, depth: Int)?, _ zone: OutlineZone) -> String {
        let page = "text/\(pages.count + 1).xhtml"
        pages.append(page)
        if zone == .body, start == nil { start = page }
        if let entry { chapters.append((Markup.line(entry.name), entry.depth, page)) }
        return page
    }

    // MARK: Contents

    private struct Chapter {
        var name: String, page: String, inside: [Chapter]
    }

    /// Something without a name, such as a dedication, isn't listed.
    private var tree: [Chapter] {
        let all = nested(chapters[...], depth: \.depth) { Chapter(name: $0.name, page: $0.page, inside: $1) }
        func named(_ chapters: [Chapter]) -> [Chapter] {
            chapters.compactMap { chapter in
                let inside = named(chapter.inside)
                if chapter.name.isEmpty, inside.isEmpty { return nil }
                return Chapter(name: chapter.name.isEmpty ? "–" : chapter.name, page: chapter.page, inside: inside)
            }
        }
        let result = named(all)
        return result.isEmpty ? [Chapter(name: title, page: start ?? pages[0], inside: [])] : result
    }

    var contents: String {
        func list(_ chapters: [Chapter]) -> String {
            "<ol>" + chapters.map { chapter in
                "<li><a href=\"\(chapter.page)\"\(Markup.direction(chapter.name))>\(XMLText.escaped(chapter.name))</a>"
                    + (chapter.inside.isEmpty ? "" : list(chapter.inside)) + "</li>\n"
            }.joined() + "</ol>"
        }
        var body = "<nav epub:type=\"toc\" role=\"doc-toc\">\(list(tree))</nav>\n"
        if let start { body += "<nav epub:type=\"landmarks\" hidden=\"hidden\"><ol><li><a epub:type=\"bodymatter\" href=\"\(start)\">\(XMLText.escaped(title))</a></li></ol></nav>\n" }
        return Markup.document(title: title, language, style: "book.css", body: "<body>\n\(body)</body>")
    }

    /// The same contents once more, for programs that only know version 2 of the format.
    var olderContents: String {
        var count = 0, deepest = 1
        func points(_ chapters: [Chapter], _ depth: Int) -> String {
            deepest = max(deepest, depth)
            return chapters.map { chapter in
                count += 1
                return "<navPoint id=\"n\(count)\" playOrder=\"\(count)\"><navLabel><text>\(XMLText.escaped(chapter.name))</text></navLabel>"
                    + "<content src=\"\(chapter.page)\"/>\(points(chapter.inside, depth + 1))</navPoint>\n"
            }.joined()
        }
        let map = points(tree, 1)
        return """
            <?xml version="1.0" encoding="UTF-8"?>
            <ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1"><head>\
            <meta name="dtb:uid" content="\(identifier)"/><meta name="dtb:depth" content="\(deepest)"/>\
            <meta name="dtb:totalPageCount" content="0"/><meta name="dtb:maxPageNumber" content="0"/></head>
            <docTitle><text>\(XMLText.escaped(title))</text></docTitle>
            <navMap>\(map)</navMap></ncx>
            """
    }

    // MARK: The book

    /// That of the project, so that every edition of a book is known as the same one. It was made at random.
    private var identifier: String { "urn:uuid:\(id.uuid.uuidString.lowercased())" }

    var document: String {
        let tag = Markup.tag(language)
        var about = "<dc:identifier id=\"book-id\">\(identifier)</dc:identifier>\n<dc:title>\(XMLText.escaped(title))</dc:title>\n"
        if !author.isEmpty { about += "<dc:creator>\(XMLText.escaped(author))</dc:creator>\n" }
        about += "<dc:language>\(tag ?? "und")</dc:language>\n"
        var facts = [("dcterms:modified", day.formatted(.iso8601.year().month().day()) + "T00:00:00Z")]
        facts += [("schema:accessMode", "textual")] + (pictures.isEmpty ? [] : [("schema:accessMode", "visual")])
        if describesPictures { facts.append(("schema:accessModeSufficient", "textual")) }
        var features = ["tableOfContents", "readingOrder", "structuralNavigation", "displayTransformability"]
        if !pictures.isEmpty, describesPictures { features.append("alternativeText") }
        facts += features.map { ("schema:accessibilityFeature", $0) } + [("schema:accessibilityHazard", "none")]
        about += facts.map { "<meta property=\"\($0)\">\($1)</meta>\n" }.joined()

        var files = "<item id=\"contents\" href=\"contents.xhtml\" media-type=\"application/xhtml+xml\" properties=\"nav\"/>\n"
        files += "<item id=\"older-contents\" href=\"contents.ncx\" media-type=\"application/x-dtbncx+xml\"/>\n"
        files += "<item id=\"style\" href=\"book.css\" media-type=\"text/css\"/>\n"
        for (index, page) in pages.enumerated() { files += "<item id=\"page\(index + 1)\" href=\"\(page)\" media-type=\"application/xhtml+xml\"/>\n" }
        for (index, picture) in pictures.enumerated() { files += "<item id=\"picture\(index + 1)\" href=\"\(picture.path)\" media-type=\"\(picture.type)\"/>\n" }

        // Which way the pages turn.
        let turns = Locale.Language(identifier: language.name.string).characterDirection == .rightToLeft ? " page-progression-direction=\"rtl\"" : ""
        return """
            <?xml version="1.0" encoding="UTF-8"?>
            <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="book-id"\(tag.map { " xml:lang=\"\($0)\"" } ?? "")>
            <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
            \(about)</metadata>
            <manifest>
            \(files)</manifest>
            <spine toc="older-contents"\(turns)>\(pages.indices.map { "<itemref idref=\"page\($0 + 1)\"/>" }.joined())</spine>
            </package>
            """
    }
}

/// What every page of an e-book is made of.
enum Markup {
    static func document(title: String, _ language: LanguageTag, style: String, body: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE html>
        <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"\(spoken(language))>
        <head><title>\(XMLText.escaped(title.isEmpty ? "Untitled" : title))</title><link rel="stylesheet" type="text/css" href="\(style)"/></head>
        \(body)
        </html>
        """
    }

    /// In one line, for a list or a description. Empty if nobody would see anything.
    static func line(_ words: String) -> String {
        var result = String.UnicodeScalarView()
        for scalar in words.unicodeScalars {
            switch Letter(scalar) {
            case .itself: result.append(scalar)
            case .lineBreak, .wideSpace: result.append(" ")
            case .nothing: break
            }
        }
        return String(result).trimmingCharacters(in: .whitespaces)
    }

    /// The language of a piece of text, for its voice and its hyphens.
    static func spoken(_ language: LanguageTag) -> String { tag(language).map { " lang=\"\($0)\" xml:lang=\"\($0)\"" } ?? "" }

    /// Which way a paragraph runs. From left to right goes without saying.
    static func direction(_ text: String) -> String { Direction.startsRightToLeft(text.unicodeScalars) ? " dir=\"rtl\"" : "" }

    /// Nil if it isn't built like a language tag. Programs refuse a book over one.
    static func tag(_ language: LanguageTag) -> String? {
        let name = language.name.string
        return name.wholeMatch(of: /(?i)([a-z]{2,3}(-[a-z]{4})?(-([a-z]{2}|[0-9]{3}))?(-([a-z0-9]{5,8}|[0-9][a-z0-9]{3}))*(-x(-[a-z0-9]{1,8})+)?|x(-[a-z0-9]{1,8})+)/) == nil ? nil : name
    }
}
