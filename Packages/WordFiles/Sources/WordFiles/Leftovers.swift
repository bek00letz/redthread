import Foundation
import ProjectModel

/// The general rule for a Word file: words that nobody asked for are reported, wherever they stand and whatever
/// the thing around them is called. No list of known elements has to be complete for that.
enum Leftovers {
    /// Text that is a measure or an instruction for the word processor.
    private static let plumbingText: Set<String> = [
        "posOffset", "align", "pctWidth", "pctHeight", "pctPosHOffset", "pctPosVOffset", "instrText", "delInstrText", "fldData",
        "f", "formatCode",
    ]
    /// Attributes that hold words, however few.
    private static let wordy: Set<String> = ["string", "displaytext", "descr", "alt", "title", "caption", "text", "tooltip", "label"]
    /// `w:val` says something else on every element. On these it holds words.
    private static let wordyElements: Set<String> = ["listEntry", "helpText", "statusText", "tblCaption", "tblDescription"]
    /// Attributes and elements that hold names, colours and addresses. Two words there are not the author's.
    private static let plumbingAttributes: Set<String> = [
        "name", "style", "path", "eqn", "requires", "ignorable", "mustunderstand", "processcontent", "ascii", "hansi", "cs", "eastasia",
        "typeface", "progid", "instr", "adj", "type", "id", "class", "uri", "href", "target", "author", "initials", "date", "anchor",
        "lastvalue", "prefixmappings", "xpath", "spid",
    ]
    private static let plumbingElements: Set<String> = [
        "rFonts", "lang", "alias", "tag", "pStyle", "rStyle", "tblStyle", "docPartGallery", "docPartCategory", "dateFormat", "numFmt",
    ]

    static func local(_ name: String) -> String { name.lastIndex(of: ":").map { String(name[name.index(after: $0)...]) } ?? name }

    static func holdsWords(_ node: XMLNode) -> Bool { !plumbingText.contains(local(node.name)) }

    /// Everything readable below an element that nobody asked for.
    /// - Parameter taken: words of attributes that are already in the book or in the report.
    static func words(in node: XMLNode, taken: Set<String>) -> [String] {
        var left: [(text: String, isTwin: Bool)] = [], read = ""
        gather(node, isTwin: false, &left, &read)
        if left.isEmpty { return [] }
        read = bare(read)
        var seen = taken
        return left.compactMap { text, isTwin in
            let bare = bare(text)
            // What is there for older programs says the same thing twice, and so do descriptions of pictures.
            if bare.isEmpty || seen.contains(bare) || isTwin && read.contains(bare) { return nil }
            seen.insert(bare)
            return text
        }
    }

    static func bare(_ text: String) -> String { text.filter { !$0.isWhitespace } }

    private static func gather(_ node: XMLNode, isTwin: Bool, _ left: inout [(text: String, isTwin: Bool)], _ read: inout String) {
        if node.isRead {
            read += node.peeked
        } else if !node.peeked.isEmpty, holdsWords(node), node.peeked.contains(where: { !$0.isWhitespace }) {
            left.append((node.peeked, isTwin))
        }
        if !node.attributes.isEmpty, !plumbingElements.contains(local(node.name)) {
            for (name, value) in node.attributes.sorted(by: { $0.key < $1.key }) where isWords(value, in: name, of: node) {
                left.append((value, true))
            }
        }
        for child in node.children { gather(child, isTwin: isTwin || node.name == "mc:AlternateContent", &left, &read) }
    }

    private static func isWords(_ value: String, in name: String, of node: XMLNode) -> Bool {
        // The title of a linked file, not of the picture.
        if value.isEmpty || name == "o:title" || name.hasPrefix("xmlns") { return false }
        let own = local(name).lowercased()
        if wordy.contains(own) || own == "val" && wordyElements.contains(local(node.name)) { return value.contains { $0.isLetter || $0.isNumber } }
        if plumbingAttributes.contains(own) || !value.contains(" ") { return false }
        return value.split(separator: " ").count { word in
            let letters = word.trimmingCharacters(in: .punctuationCharacters)
            return letters.count > 1 && letters.allSatisfy(\.isLetter)
        } > 1
    }
}

/// What a part of the file is for, by the kind of link that leads to it.
enum PartKind {
    /// How the document looks and works, or words that are read elsewhere. Nothing in these is lost.
    private static let plumbing: Set<String> = [
        "styles", "styleswitheffects", "settings", "websettings", "fonttable", "font", "theme", "themeoverride", "numbering", "image", "hdphoto",
        "thumbnail", "extended-properties", "officedocument", "customxmlprops", "vbaproject", "wordvbadata", "printersettings", "attachedtemplate",
        "people", "commentsextended", "commentsids", "commentsextensible", "diagramlayout", "diagramquickstyle", "diagramcolors",
        "diagramdrawing", "chartstyle", "chartcolorstyle", "keymapcustomizations", "origin", "signature", "extensibility",
    ]

    static func isPlumbing(_ type: String?, _ part: String) -> Bool {
        if let type, plumbing.contains(type.lowercased()) { return true }
        let name = part.lowercased()
        return name.hasSuffix(".rels") || name == "[content_types].xml" || name.hasPrefix("__macosx/") || name.hasSuffix(".ds_store")
            || name.hasSuffix("vbaproject.bin") || name.contains("/media/") || ["docprops/app.xml", "docprops/meta.xml", "mimetype"].contains(name)
    }
}

extension BodyReader {
    /// What the author once wrote about the document itself.
    func readDetails(_ about: XMLNode) {
        for name in ["dc:subject", "dc:description", "cp:keywords", "cp:category"] {
            guard let words = about.first(name)?.text.trimmingCharacters(in: .whitespacesAndNewlines), !words.isEmpty else { continue }
            leaveOut(.documentDetails, words)
        }
    }

    /// Goes through every part of the file that nothing led to so far. Whatever holds words is named, also when nobody
    /// knows what the part is for.
    func readOtherParts() {
        let types = partTypes()
        for part in archive.unopened {
            let type = types[ZipReader.key(part)]
            if PartKind.isPlumbing(type, part) { continue }
            let name = part.split(separator: "/").last.map(String.init) ?? part
            if type?.lowercased() == "custom-properties" {
                guard let root = (try? archive.xml(part)) ?? nil else { continue }
                // Other programs keep numbers and codes here. Two words together were written by somebody.
                for detail in root.children.map({ words(in: $0) }) where detail.contains(" ") && detail.contains(where: \.isLetter) {
                    leaveOut(.documentDetails, detail)
                }
            } else if let inside = InsertedFile.read(part, in: archive) {
                leaveOut(.embeddedObjects, ([name] + inside.words).joined(separator: "\n"))
            } else if let root = (try? archive.xml(part)) ?? nil {
                let found = words(in: root) + "\n" + Leftovers.words(in: root, taken: []).joined(separator: "\n")
                for line in found.split(separator: "\n").map({ $0.trimmingCharacters(in: .whitespaces) }) where line.contains(where: \.isLetter) {
                    leaveOut(.unrecognised, line)
                }
            } else {
                leaveOut(.embeddedObjects, name)
            }
        }
    }

    /// The kind of link that leads to each part, followed through the whole file.
    private func partTypes() -> [String: String] {
        var types: [String: String] = [:], waiting = ["", archive.mainPart], seen: Set<String> = []
        while let part = waiting.popLast() {
            guard seen.insert(ZipReader.key(part)).inserted else { continue }
            for link in ((try? archive.links(of: part)) ?? [:]).values where !link.isExternal {
                let target = WordArchive.resolve(link.target, from: part)
                if types[ZipReader.key(target)] == nil { types[ZipReader.key(target)] = link.type }
                waiting.append(target)
            }
        }
        return types
    }
}

/// A file inside a Word file, or on the clipboard, turned into paragraphs.
struct DraftedText {
    var paragraphs: [DraftParagraph] = []
    var report = WordReport()
    var pictures: [AssetName: Data] = [:]

    /// Everything readable, for a place that can only take words.
    var words: [String] { paragraphs.map(\.block.everyWord).filter { !$0.isEmpty } + report.lines(.leftOut).flatMap(\.items).map(\.text).filter { !$0.isEmpty } }
}

enum InsertedFile {
    /// Reads a part that is a whole document of its own. Nil if it is none, or none that can be read here.
    static func read(_ part: String, in archive: WordArchive) -> DraftedText? {
        guard let data = (try? archive.read(part, limit: archive.limits.textPartBytes)) ?? nil else { return nil }
        let start = [UInt8](data.prefix(1024)), type = part.split(separator: ".").last?.lowercased() ?? ""
        if start.starts(with: [0x50, 0x4B]) {
            guard archive.limits.nesting > 0 else { return nil }
            var limits = archive.limits
            limits.nesting -= 1
            limits.allBytes = min(limits.allBytes, archive.remaining)
            guard let inside = try? WordManuscript.read(data, limits: limits) else { return nil }
            var paragraphs = inside.drafts
            // They divide the book they came from, not this one.
            for index in paragraphs.indices { paragraphs[index].marks = [] }
            return DraftedText(paragraphs: paragraphs, report: inside.report, pictures: inside.pictures)
        }
        if start.starts(with: Array("{\\rtf".utf8)) {
            guard var inside = RichText.read(data) else { return nil }
            inside.paragraphs = RichText.trimmed(inside.paragraphs)
            return inside
        }
        let text = String(decoding: start, as: UTF8.self).lowercased()
        if ["html", "htm", "xhtml"].contains(type) || text.contains("<html") && !text.contains("mime-version") { return WebPage.read(data) }
        if type == "txt", let file = PlainText(data) {
            var inside = plain(file.text)
            inside.report.add(lettersOf: file, in: inside.paragraphs)
            return inside
        }
        return nil
    }

    static func plain(_ words: String) -> DraftedText {
        DraftedText(paragraphs: Fragment(plain: words).lines.map { line in
            var block = DraftBlock()
            for case .text(let text, _) in line.inlines { block.append(DraftText(text: text.string)) }
            return DraftParagraph(block: block)
        })
    }
}

extension DraftBlock {
    /// The words of the paragraph with those of its notes and pictures.
    var everyWord: String {
        inlines.map { inline in
            switch inline {
            case .text(let run): run.text
            case .note(let blocks): " [\(blocks.map(\.everyWord).joined(separator: " "))] "
            case .picture(let picture): ([picture.alternativeText] + picture.caption.map(\.everyWord)).filter { !$0.isEmpty }.map { "[\($0)]" }.joined(separator: " ")
            }
        }.joined()
    }
}
