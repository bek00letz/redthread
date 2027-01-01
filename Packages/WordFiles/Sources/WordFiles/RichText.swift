import AppKit
import ProjectModel

/// Reads rich text as other apps put it on the clipboard, or into a Word file.
///
/// macOS reads the letters and their looks, but passes over notes, comments, text boxes and most pictures without a word.
/// So those are lifted out first, each is read by itself, and it goes back to where it was or into the report.
struct RichText {
    private enum Found {
        case note([RichPiece])
        case picture(data: Data?, words: String)
        /// Words that stand in the line.
        case words(String)
        /// A box. It follows the paragraph it hangs on.
        case box([RichPiece])
    }

    private struct State {
        var isHidden = false
        var isDeleted = false
        var font: Int?
        var lost: WordReport.Subject? { isDeleted ? .deletedText : isHidden ? .hiddenText : nil }
    }

    /// The fonts and colours, which every part needs to be read by itself.
    private let head: [RichPiece]
    private let files: [String: FileWrapper]
    /// Stands where something was lifted out. Drawn anew each time, so no text can hold it by chance.
    private let sign: String
    private var found: [Found] = []
    private var losing: (subject: WordReport.Subject, pieces: [RichPiece])?
    private var report = WordReport()
    private var pictures: [AssetName: Data] = [:]

    /// - Parameter files: the pictures beside the text, where the clipboard brings them.
    /// - Returns: the paragraphs. The last one is empty if the text ends with a paragraph break.
    static func read(_ data: Data, files: [String: FileWrapper] = [:]) -> DraftedText? {
        (try? onThreadOfItsOwn { readHere(data, files) }) ?? nil
    }

    private static func readHere(_ data: Data, _ files: [String: FileWrapper]) -> DraftedText? {
        guard let pieces = RichPiece.read(data) else { return nil }
        var reader = RichText(pieces, files)
        let body = pieces.filter { piece in
            guard case .group(let inside) = piece else { return true }
            return !headGroups.contains(RichPiece.purpose(inside).name)
        }
        guard let paragraphs = reader.paragraphs(body) else { return nil }
        return DraftedText(paragraphs: paragraphs.flatMap { $0.cut($0.lineBreak) }, report: reader.report, pictures: reader.pictures)
    }

    /// Rich text together with its pictures in one piece of data.
    static func read(flat data: Data) -> DraftedText? {
        guard let all = FileWrapper(serializedRepresentation: data), all.isDirectory, var files = all.fileWrappers,
              let text = files.removeValue(forKey: textName)?.regularFileContents else { return nil }
        return read(text, files: files)
    }

    private static let textName = "TXT.rtf"
    private static let headGroups: Set<String> = ["fonttbl", "colortbl", "expandedcolortbl"]
    private static let headWords: Set<String> = ["rtf", "ansi", "mac", "pc", "pca", "ansicpg", "deff", "uc", "cocoartf", "cocoatextscaling", "cocoaplatform"]

    private init(_ pieces: [RichPiece], _ files: [String: FileWrapper]) {
        head = pieces.filter { piece in
            switch piece {
            case .word(let name, _): Self.headWords.contains(name)
            case .group(let inside): Self.headGroups.contains(RichPiece.purpose(inside).name)
            default: false
            }
        }.map { piece in
            guard case .group(let inside) = piece, RichPiece.purpose(inside).name == "fonttbl" else { return piece }
            return .group(Self.fontsOfEveryMac(inside))
        }
        self.files = files
        sign = "\u{F8E0}" + String(String.UnicodeScalarView((0..<8).map { _ in Unicode.Scalar(UInt32.random(in: 0xF000...0xF7FF))! })) + "\u{F8E1}"
    }

    /// macOS puts an upright font in the place of one that isn't there, and italics that were only in its name are gone. The
    /// font is of no use to a book, so one that every Mac has can stand for it.
    private static func fontsOfEveryMac(_ table: [RichPiece]) -> [RichPiece] {
        table.map { piece in
            switch piece {
            case .group(let inside): return .group(fontsOfEveryMac(inside))
            case .text(let bytes):
                let face = Typeface(String(decoding: bytes, as: UTF8.self))
                return face == Typeface() ? piece : .text(Array((face.onEveryMac + ";").utf8)[...])
            default: return piece
            }
        }
    }

    // MARK: Lifting out

    /// Groups that hold names, codes and settings. Nobody sees these on a page.
    private static let plumbing: Set<String> = [
        "info", "generator", "atnid", "atnauthor", "atndate", "atnref", "atntime", "atnicn", "atnparent", "atrfstart", "atrfend", "bkmkstart",
        "bkmkend", "themedata", "colorschememapping", "latentstyles", "datastore", "rsidtbl", "xmlnstbl", "mmathPr", "ftnsep", "ftnsepc", "ftncn",
        "aftnsep", "aftnsepc", "aftncn", "pnseclvl", "pgptbl", "revtbl", "wgrffmtfilter", "template", "docvar", "userprops", "passwordhash", "password",
        "nonshppict", "objdata", "objclass", "objname", "objalias", "objsect", "objtime", "blipuid", "picprop", "private", "filetbl", "panose",
        "falt", "fontemb", "fontfile", "factoidname", "background", "listpicture", "protusertbl", "oldcprops", "oldpprops", "oldtprops", "oldsprops",
        "defchp", "defpap", "datafield", "fldtype", "hlinkbase", "gridtbl", "writereservhash", "xmlopen", "xmlattrname", "xmlattrvalue", "xmlclose",
        "mailmerge", "ebcstart", "ebcend", "nextfile", "nesttableprops", "nonesttables", "htmltag", "mhtmltag", "xe", "tc", "rxe", "txe",
        "moveFromRangeStart", "mvfmf", "mvfml", "mvtof", "mvtol", "blipbmp", "stylesheet", "tsnowrap",
    ]
    /// Groups macOS itself reads.
    private static let known: Set<String> = [
        "listtable", "listoverridetable", "listtext", "pntext", "pn", "NeXTGraphic", "levelmarker", "levelnumbers", "leveltext", "glyphtable",
    ]
    private static let letters: Set<String> = [
        "u", "tab", "line", "emdash", "endash", "lquote", "rquote", "ldblquote", "rdblquote", "bullet", "emspace", "enspace", "qmspace",
    ]

    private mutating func clean(_ pieces: some Sequence<RichPiece>, _ state: State) -> [RichPiece] {
        var state = state, result: [RichPiece] = []
        for piece in pieces {
            switch piece {
            case .word("v", let number): state.isHidden = number != 0
            case .word("deleted", let number): state.isDeleted = number != 0
            // The number of a note. The book counts them itself.
            case .word("chftn", _), .word("chatn", _): break
            case .word(let name, let number) where !Self.letters.contains(name):
                if name == "plain" { state.isHidden = false; state.isDeleted = false }
                if name == "f" { state.font = number }
                if losing != nil, name == "par" { losing?.pieces.append(piece) }
                result.append(piece)
            case .word, .text, .byte, .sign:
                if let subject = state.lost { lose(piece, subject, state) } else {
                    finishLosing()
                    result.append(piece)
                }
            case .binary: break
            case .group(let inside): cleanGroup(inside, state, &result)
            }
        }
        return result
    }

    private mutating func lose(_ piece: RichPiece, _ subject: WordReport.Subject, _ state: State) {
        if losing?.subject != subject {
            finishLosing()
            losing = (subject, [])
        }
        if let font = state.font { losing?.pieces.append(.word("f", font)) }
        losing?.pieces.append(piece)
    }

    private mutating func finishLosing() {
        guard let lost = losing else { return }
        losing = nil
        let words = words(lost.pieces)
        if !words.isEmpty { report.add(lost.subject, text: words) }
    }

    private mutating func cleanGroup(_ inside: [RichPiece], _ state: State, _ result: inout [RichPiece]) {
        let (name, canBeSkipped, rest) = RichPiece.purpose(inside)
        switch name {
        case "footnote": result.append(lift(.note(Array(rest))))
        case "annotation":
            report.add(.comments, text: words(rest))
        case "header", "headerl", "headerr", "headerf", "footer", "footerl", "footerr", "footerf":
            let words = words(rest)
            if words.contains(where: \.isLetter) { report.add(.headersAndFooters, text: words) }
        case "pict": result.append(lift(Self.picture(inside, described: "")))
        case "shppict": result += clean(rest, state)
        case "upr": result.append(.group(clean(RichPiece.groups("ud", in: rest).first ?? rest, state)))
        case "shp", "shpgrp", "do", "shptxt", "dptxbxtext": liftShape(inside, state, &result)
        case "mmath", "moMath", "moMathPara":
            let words = words(Self.equation(inside))
            if !words.isEmpty { result.append(lift(.words(words))) }
        case "object":
            if let shown = RichPiece.groups("result", in: rest).first { result.append(.group(clean(shown, state))) } else {
                report.add(.embeddedObjects, text: RichPiece.groups("objclass", in: rest).first.map { words($0) } ?? "")
            }
        case "field": cleanField(inside, state, &result)
        case "fldinst": result.append(.group(inside))
        case _ where Self.plumbing.contains(name): break
        case _ where Self.known.contains(name): result.append(.group(inside))
        case _ where canBeSkipped:
            // Every reader may pass over these. So it is said, if there were words in it.
            let words = words(rest)
            let isCode = !words.contains(" ") && words.count > 40
            if !isCode, words.contains(where: \.isLetter) { report.add(.unrecognised, text: words) }
        default: result.append(.group(clean(inside, state)))
        }
    }

    /// Puts a sign where something was, and remembers what.
    private mutating func lift(_ thing: Found) -> RichPiece {
        finishLosing()
        found.append(thing)
        let digits = String(found.count - 1).unicodeScalars.map { Unicode.Scalar(0xF8D0 + $0.value - 0x30)! }
        let scalars = Array(sign.unicodeScalars) + digits + ["\u{F8E2}"]
        return .group([.word("uc", 0)] + scalars.map { .word("u", Int($0.value) - 65536) })
    }

    private mutating func liftShape(_ inside: [RichPiece], _ state: State, _ result: inout [RichPiece]) {
        var isEmpty = true, words = "", drawn: [[RichPiece]] = []
        func value(_ pieces: ArraySlice<RichPiece>) -> ArraySlice<RichPiece> { RichPiece.groups("sv", in: pieces).first ?? [] }
        func ascii(_ pieces: ArraySlice<RichPiece>) -> String {
            pieces.map { if case .text(let bytes) = $0 { String(decoding: bytes, as: UTF8.self) } else { "" } }.joined()
        }
        var boxes: [ArraySlice<RichPiece>] = [], letterings: [ArraySlice<RichPiece>] = [], description: ArraySlice<RichPiece> = []
        func look(_ pieces: [RichPiece]) {
            let (name, _, rest) = RichPiece.purpose(pieces)
            switch name {
            case "shptxt", "dptxbxtext": boxes.append(rest)
            // The same once more, for older programs.
            case "shprslt": break
            case "sp":
                switch ascii(RichPiece.groups("sn", in: rest).first ?? []) {
                case "gtextUNICODE": letterings.append(value(rest))
                case "wzDescription": description = value(rest)
                case "pib":
                    for case .group(let inside) in value(rest) where RichPiece.purpose(inside).name == "pict" { drawn.append(inside) }
                default: break
                }
            default: for case .group(let inside) in pieces { look(inside) }
            }
        }
        look(inside)
        if !description.isEmpty { words = self.words(description) }
        for picture in drawn {
            isEmpty = false
            result.append(lift(Self.picture(picture, described: words)))
        }
        for box in boxes + letterings {
            isEmpty = false
            result.append(lift(.box(Array(box))))
        }
        guard isEmpty else { return }
        if let old = RichPiece.groups("shprslt", in: inside).first {
            result += clean(old, state)
        } else {
            report.add(.drawings, text: words)
        }
    }

    private mutating func cleanField(_ inside: [RichPiece], _ state: State, _ result: inout [RichPiece]) {
        let shown = RichPiece.groups("fldrslt", in: inside).first ?? []
        let choices = RichPiece.groups("ffl", in: inside).map { words($0) }
        if !choices.isEmpty {
            // 25 stands for none.
            let picked = RichPiece.number("ffres", in: inside).flatMap { $0 == 25 ? nil : $0 } ?? RichPiece.number("ffdefres", in: inside) ?? 0
            let before = words(shown)
            if before.isEmpty, choices.indices.contains(picked) { result.append(lift(.words(choices[picked]))) }
            let others = choices.enumerated().filter { $0.offset != picked && !$0.element.isEmpty }.map(\.element)
            if !others.isEmpty { report.add(.fieldChoices, text: others.joined(separator: ", ")) }
            if before.isEmpty { return }
        }
        result.append(.group(inside.map { piece in
            guard case .group(let part) = piece, RichPiece.purpose(part).name == "fldrslt" else { return piece }
            return .group(clean(part, state))
        }))
    }

    /// An equation keeps its signs and letters. How they stand above each other is lost.
    private static func equation(_ pieces: [RichPiece]) -> [RichPiece] {
        pieces.compactMap { piece in
            switch piece {
            case .group(let inside):
                let name = RichPiece.purpose(inside).name
                return name.hasSuffix("Pr") || name == "mmathPict" ? nil : .group(equation(inside))
            case .sign(0x2A): return nil
            case .word(let name, _): return letters.contains(name) ? piece : nil
            default: return piece
            }
        }
    }

    private static func picture(_ inside: [RichPiece], described words: String) -> Found {
        var bytes: [UInt8] = []
        for piece in inside {
            if case .binary(let data) = piece { return .picture(data: Data(data), words: words) }
            if case .text(let text) = piece { bytes += text }
        }
        var data = Data(capacity: bytes.count / 2), half: UInt8?
        for byte in bytes {
            let digit: UInt8
            switch byte {
            case 0x30...0x39: digit = byte - 0x30
            case 0x41...0x46: digit = byte - 0x37
            case 0x61...0x66: digit = byte - 0x57
            default: continue
            }
            if let first = half { data.append(first << 4 | digit); half = nil } else { half = digit }
        }
        var described = words
        if described.isEmpty {
            for property in RichPiece.groups("sp", in: inside) {
                let name = RichPiece.groups("sn", in: property).first ?? []
                guard case .text(let bytes)? = name.first, String(decoding: bytes, as: UTF8.self) == "wzDescription" else { continue }
                described = (RichPiece.groups("sv", in: property).first ?? []).map {
                    if case .text(let bytes) = $0 { String(decoding: bytes, as: UTF8.self) } else { "" }
                }.joined()
            }
        }
        return .picture(data: data, words: described)
    }

    // MARK: Reading

    private mutating func words(_ pieces: some Sequence<RichPiece>) -> String {
        (paragraphs(Array(pieces)) ?? []).map(\.block.everyWord).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private mutating func paragraphs(_ pieces: [RichPiece]) -> [DraftParagraph]? {
        // What is being left out around this one has nothing to do with it.
        let outer = losing
        losing = nil
        let body = clean(pieces, State())
        finishLosing()
        losing = outer
        var bytes: [UInt8] = []
        RichPiece.group(head + body).write(to: &bytes)
        guard let text = attributed(Data(bytes)) else { return nil }
        return drafts(text)
    }

    private func attributed(_ data: Data) -> NSAttributedString? {
        guard !files.isEmpty else { return NSAttributedString(rtf: data, documentAttributes: nil) }
        var all = files
        all[Self.textName] = FileWrapper(regularFileWithContents: data)
        return NSAttributedString(rtfdFileWrapper: FileWrapper(directoryWithFileWrappers: all), documentAttributes: nil)
    }

    private mutating func drafts(_ text: NSAttributedString) -> [DraftParagraph] {
        var result: [DraftParagraph] = [], block = DraftBlock(), boxes: [[RichPiece]] = []
        var lineBreak = DraftParagraph.LineBreak.line
        func finish(_ reader: inout RichText) {
            result.append(DraftParagraph(block: block, lineBreak: lineBreak))
            block = DraftBlock()
            let waiting = boxes
            boxes = []
            for box in waiting { result += Self.trimmed(reader.paragraphs(box) ?? []) }
        }
        let string = text.string as NSString
        var position = 0
        while position <= string.length {
            let next = string.range(of: sign, range: NSRange(location: position, length: string.length - position))
            let end = next.location == NSNotFound ? string.length : next.location
            text.enumerateAttributes(in: NSRange(location: position, length: end - position)) { attributes, range, _ in
                lineBreak = Self.lineBreak(attributes[.paragraphStyle] as? NSParagraphStyle)
                if let attachment = attributes[.attachment] as? NSTextAttachment { return addFile(attachment, to: &block) }
                let run = Self.run(attributes)
                for (index, line) in Fragment(plain: string.substring(with: range)).lines.enumerated() {
                    if index > 0 { finish(&self) }
                    for case .text(let words, _) in line.inlines {
                        var piece = run
                        piece.text = words.string
                        block.append(piece)
                    }
                }
            }
            if next.location == NSNotFound { break }
            var number = 0
            position = next.upperBound
            while position < string.length, (0xF8D0...0xF8D9).contains(string.character(at: position)) {
                number = number * 10 + Int(string.character(at: position)) - 0xF8D0
                position += 1
            }
            position += 1
            guard found.indices.contains(number) else { continue }
            switch found[number] {
            case .note(let pieces): addNote(pieces, to: &block)
            case .words(let words): block.append(DraftText(text: words))
            case .box(let pieces): boxes.append(pieces)
            case .picture(let data, let words):
                if let data, let name = PictureFile.name(of: data) { add(name, data, words, to: &block) } else { report.add(.unreadablePictures, text: words) }
            }
        }
        finish(&self)
        return result
    }

    private mutating func addNote(_ pieces: [RichPiece], to block: inout DraftBlock) {
        var blocks = Self.trimmed(paragraphs(pieces) ?? []).map(\.block)
        // The space between the number and the words.
        if case .text(var run)? = blocks.first?.inlines.first, let first = run.text.first, first == " " || first == "\t" {
            run.text.removeFirst()
            blocks[0].inlines.removeFirst()
            if !run.text.isEmpty { blocks[0].inlines.insert(.text(run), at: 0) }
        }
        block.inlines.append(.note(blocks.isEmpty ? [DraftBlock()] : blocks))
        report.add(.notes)
    }

    private mutating func add(_ name: AssetName, _ data: Data, _ words: String, to block: inout DraftBlock) {
        pictures[name] = data
        report.add(.pictures)
        block.inlines.append(.picture(DraftPicture(asset: name, alternativeText: words)))
    }

    private mutating func addFile(_ attachment: NSTextAttachment, to block: inout DraftBlock) {
        let file = attachment.fileWrapper
        guard let data = file?.regularFileContents ?? attachment.contents else { return report.add(.unreadablePictures) }
        guard let name = PictureFile.name(of: data) else {
            return report.add(.embeddedObjects, text: file?.preferredFilename ?? file?.filename ?? "")
        }
        add(name, data, "", to: &block)
    }

    /// Without the empty paragraphs at the end, which every part of rich text has.
    static func trimmed(_ paragraphs: [DraftParagraph]) -> [DraftParagraph] {
        var paragraphs = paragraphs
        while paragraphs.last?.block.inlines.isEmpty == true { paragraphs.removeLast() }
        return paragraphs
    }

    private static func lineBreak(_ style: NSParagraphStyle?) -> DraftParagraph.LineBreak {
        guard let style else { return .paragraph }
        if !style.textLists.isEmpty { return .inOnePiece }
        let isSeen = style.paragraphSpacing > 0 || style.paragraphSpacingBefore > 0 || style.firstLineHeadIndent != style.headIndent
        return isSeen ? .line : .paragraph
    }

    private static func run(_ attributes: [NSAttributedString.Key: Any]) -> DraftText {
        var run = DraftText(text: "")
        if let traits = (attributes[.font] as? NSFont)?.fontDescriptor.symbolicTraits {
            if traits.contains(.italic) { run.styles.insert(.emphasis) }
            if traits.contains(.bold) { run.styles.insert(.strong) }
        }
        func isSet(_ key: NSAttributedString.Key) -> Bool { (attributes[key] as? Int ?? 0) != 0 }
        if isSet(.strikethroughStyle) { run.styles.insert(.strikethrough) }
        if let raised = attributes[.superscript] as? Int, raised != 0 { run.styles.insert(raised > 0 ? .superscript : .subscript) }
        run.link = (attributes[.link] as? URL)?.absoluteString ?? attributes[.link] as? String
        if run.link == nil, isSet(.underlineStyle) { run.styles.insert(.underline) }
        return run
    }
}
