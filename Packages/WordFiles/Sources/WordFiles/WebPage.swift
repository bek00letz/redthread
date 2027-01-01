import Foundation
@preconcurrency import libxml2
import ProjectFile
import ProjectModel

/// Reads the text of a web page: from a browser's clipboard, or from inside a Word file.
///
/// Only what is in the data itself is read. Nothing is run and nothing is ever fetched, so a picture that is only linked
/// is named in the report and left where it is.
struct WebPage {
    private struct Look {
        var styles: Set<InlineStyle> = []
        var link: String?
        var kind = BlockKind.paragraph
        var level: Int?
        var keepsSpaces = false
        var isHidden = false
        /// What the font is by itself.
        var face = Typeface()

        var shown: Set<InlineStyle> {
            styles.union(face.isItalic ? [.emphasis] : []).union(face.isBold ? [.strong] : [])
        }
    }

    private var result = DraftedText()
    private var block = DraftBlock()
    private var level: Int?
    /// The line has nothing but spaces so far, or ends in one. The next space says nothing.
    private var endsInSpace = true
    private var depth = 0

    static func read(_ data: Data) -> DraftedText? {
        guard !data.isEmpty, data.count < Int(Int32.max) else { return nil }
        let isUTF8 = String(data: data, encoding: .utf8) != nil
        let options = Int32(HTML_PARSE_RECOVER.rawValue | HTML_PARSE_NOERROR.rawValue | HTML_PARSE_NOWARNING.rawValue | HTML_PARSE_NONET.rawValue)
        let page = data.withUnsafeBytes { bytes in
            htmlReadMemory(bytes.bindMemory(to: CChar.self).baseAddress, Int32(data.count), nil, isUTF8 ? "UTF-8" : nil, options)
        }
        guard let page else { return nil }
        defer { xmlFreeDoc(page) }
        return try? onThreadOfItsOwn {
            var reader = WebPage()
            var node = page.pointee.children
            while let current = node {
                reader.read(current, Look())
                node = current.pointee.next
            }
            reader.finishBlock(Look())
            return reader.result
        }
    }

    private static func name(_ node: xmlNodePtr) -> String { node.pointee.name.map { String(cString: $0).lowercased() } ?? "" }

    private static func attribute(_ name: String, of node: xmlNodePtr) -> String? {
        guard let value = xmlGetProp(node, name) else { return nil }
        defer { xmlFree(value) }
        return String(cString: value)
    }

    private static func words(in node: xmlNodePtr) -> String {
        guard let value = xmlNodeGetContent(node) else { return "" }
        defer { xmlFree(value) }
        return String(cString: value).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Instructions for the browser, never seen on the page.
    private static let unseen: Set<String> = ["head", "script", "style", "template", "meta", "link", "title", "base", "noscript", "rp", "colgroup", "param", "source", "track"]
    private static let blocks: Set<String> = [
        "html", "body", "p", "div", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote", "ul", "ol", "li", "table", "thead", "tbody", "tfoot", "tr", "td", "th",
        "caption", "section", "article", "header", "footer", "nav", "aside", "main", "figure", "figcaption", "pre", "address", "dl", "dt", "dd", "hr",
        "form", "fieldset", "legend", "details", "summary", "center", "textarea",
    ]

    private mutating func read(_ node: xmlNodePtr, _ outer: Look) {
        switch node.pointee.type {
        case XML_TEXT_NODE, XML_CDATA_SECTION_NODE:
            if let content = node.pointee.content { add(String(cString: content), outer) }
        case XML_ELEMENT_NODE:
            // Deeper than any real page. Its words are still taken, without their looks.
            if depth > 400 { return add(Self.words(in: node), outer) }
            depth += 1
            readElement(node, outer)
            depth -= 1
        default: break
        }
    }

    private mutating func readElement(_ node: xmlNodePtr, _ outer: Look) {
        let name = Self.name(node)
        if Self.unseen.contains(name) { return }
        var look = outer
        switch name {
        case "b", "strong": look.styles.insert(.strong)
        case "i", "em", "cite", "dfn", "var": look.styles.insert(.emphasis)
        case "u", "ins": look.styles.insert(.underline)
        case "s", "strike", "del": look.styles.insert(.strikethrough)
        case "sup": look.styles.insert(.superscript)
        case "sub": look.styles.insert(.subscript)
        case "a": look.link = Self.attribute("href", of: node).flatMap { $0.isEmpty || $0.hasPrefix("#") ? nil : $0 } ?? outer.link
        case "h1", "h2", "h3", "h4", "h5", "h6":
            look.kind = .heading
            look.level = Int(name.dropFirst())
        case "blockquote": look.kind = .quote
        case "pre", "textarea": look.keepsSpaces = true
        case "br": return breakLine(outer)
        case "img", "image": return addPicture(node)
        case "svg": return result.report.add(.drawings, text: Self.words(in: node))
        case "video", "audio", "iframe", "object", "embed", "canvas", "applet":
            return result.report.add(.embeddedObjects, text: Self.words(in: node))
        case "rt": return result.report.add(.readingAids, text: Self.words(in: node))
        case "select": return readChoices(node, outer)
        case "input":
            let kind = Self.attribute("type", of: node)?.lowercased() ?? "text"
            if ["text", "search", "email", "url", "tel", "number"].contains(kind), let value = Self.attribute("value", of: node) { add(value, outer) }
            return
        case "math": return add(Self.words(in: node), outer)
        default: break
        }
        if let style = Self.attribute("style", of: node) { Self.apply(style, to: &look) }
        if look.isHidden, !outer.isHidden {
            let words = Self.words(in: node)
            if !words.isEmpty { result.report.add(.hiddenText, text: words) }
            return
        }
        let isBlock = Self.blocks.contains(name)
        if isBlock { finishBlock(outer) }
        var child = node.pointee.children
        while let current = child {
            read(current, look)
            child = current.pointee.next
        }
        if isBlock { finishBlock(look) }
    }

    /// Only what means something in a book. A browser writes the looks of every letter beside it.
    private static func apply(_ style: String, to look: inout Look) {
        for rule in style.split(separator: ";") {
            let typed = rule.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard typed.count == 2 else { continue }
            let parts = typed.map { $0.lowercased() }
            switch parts[0] {
            case "font-weight":
                let isBold = parts[1].hasPrefix("bold") || (Int(parts[1]) ?? 0) >= 600
                if isBold { look.styles.insert(.strong) } else { look.styles.remove(.strong) }
            case "font-style":
                if parts[1].hasPrefix("italic") || parts[1].hasPrefix("oblique") { look.styles.insert(.emphasis) } else { look.styles.remove(.emphasis) }
            case "font-family": look.face = Typeface(typed[1].split(separator: ",").first.map(String.init))
            case "font":
                // The looks, the size and the fonts, in this order. What isn't said is ordinary.
                let words = typed[1].split(separator: " ")
                guard let size = words.firstIndex(where: { $0.first?.isNumber == true && $0.contains(where: { $0.isLetter || $0 == "%" }) }) else { break }
                let looks = words[..<size].map { $0.lowercased() }
                look.styles.subtract([.emphasis, .strong])
                if looks.contains(where: { $0.hasPrefix("italic") || $0.hasPrefix("oblique") }) { look.styles.insert(.emphasis) }
                if looks.contains(where: { $0.hasPrefix("bold") || (Int($0) ?? 0) >= 600 }) { look.styles.insert(.strong) }
                look.face = Typeface(words[(size + 1)...].joined(separator: " ").split(separator: ",").first.map(String.init))
            case "white-space": look.keepsSpaces = parts[1].hasPrefix("pre")
            case "display": if parts[1].hasPrefix("none") { look.isHidden = true }
            default: break
            }
        }
    }

    private mutating func add(_ words: String, _ look: Look) {
        var text = ""
        for character in words {
            // A space that doesn't break is there on purpose.
            guard character.isWhitespace, character != "\u{A0}", character != "\u{202F}", character != "\u{2007}" else {
                text.append(character)
                endsInSpace = false
                continue
            }
            if look.keepsSpaces {
                text.append(character.isNewline ? "\u{2028}" : character)
                endsInSpace = false
            } else if !endsInSpace {
                text.append(" ")
                endsInSpace = true
            }
        }
        guard !text.isEmpty else { return }
        block.kind = look.kind
        level = look.level
        block.append(DraftText(text: text, styles: look.shown, link: look.link))
    }

    private mutating func breakLine(_ look: Look) {
        block.append(DraftText(text: "\u{2028}", styles: look.shown, link: look.link))
        endsInSpace = true
    }

    private mutating func finishBlock(_ look: Look) {
        defer {
            block = DraftBlock()
            level = nil
            endsInSpace = true
        }
        // Spaces and a line break at the end of a paragraph show nothing in a browser.
        while case .text(var last)? = block.inlines.last, let end = last.text.last, end == " " || end == "\u{2028}" {
            block.inlines.removeLast()
            last.text.removeLast()
            if !last.text.isEmpty { block.inlines.append(.text(last)) }
        }
        guard !block.inlines.isEmpty else { return }
        var paragraph = DraftParagraph(block: block)
        if let level {
            paragraph.role = .heading(level)
            paragraph.headingLevel = level
        }
        // Paragraphs on a page have a gap between them, so only an empty line looks like one.
        result.paragraphs += paragraph.cut(block.kind == .paragraph ? .line : .inOnePiece)
    }

    private mutating func addPicture(_ node: xmlNodePtr) {
        let source = Self.attribute("src", of: node) ?? "", words = Self.attribute("alt", of: node) ?? ""
        // A dot that only tells somebody that the page was seen.
        if ["width", "height"].contains(where: { Self.attribute($0, of: node).flatMap { Int($0) }.map { $0 <= 1 } ?? false }) { return }
        guard source.lowercased().hasPrefix("data:"), let comma = source.firstIndex(of: ",") else {
            return result.report.add(.linkedPictures, text: words.isEmpty ? source : "\(source): \(words)")
        }
        let content = String(source[source.index(after: comma)...])
        let data = source[..<comma].lowercased().hasSuffix(";base64")
            ? Data(base64Encoded: content.removingPercentEncoding ?? content, options: .ignoreUnknownCharacters)
            : content.removingPercentEncoding.map { Data($0.utf8) }
        guard let data, let name = PictureFile.name(of: data) else { return result.report.add(.unreadablePictures, text: words) }
        result.pictures[name] = data
        result.report.add(.pictures)
        block.inlines.append(.picture(DraftPicture(asset: name, alternativeText: words)))
        endsInSpace = false
    }

    /// The one that is chosen belongs to the text.
    private mutating func readChoices(_ node: xmlNodePtr, _ look: Look) {
        var choices: [(words: String, isChosen: Bool)] = []
        func collect(_ node: xmlNodePtr) {
            var child = node.pointee.children
            while let current = child {
                if Self.name(current) == "option" {
                    choices.append((Self.words(in: current), Self.attribute("selected", of: current) != nil))
                } else { collect(current) }
                child = current.pointee.next
            }
        }
        collect(node)
        let chosen = choices.firstIndex(where: \.isChosen) ?? 0
        if choices.indices.contains(chosen) { add(choices[chosen].words, look) }
        let others = choices.enumerated().filter { $0.offset != chosen && !$0.element.words.isEmpty }.map(\.element.words)
        if !others.isEmpty { result.report.add(.fieldChoices, text: others.joined(separator: ", ")) }
    }
}
