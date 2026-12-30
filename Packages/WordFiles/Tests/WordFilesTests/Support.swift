import CoreGraphics
import Foundation
import ImageIO
import ProjectModel
import UniformTypeIdentifiers
@testable import WordFiles

/// The same numbers every time for the same seed.
struct Dice: RandomNumberGenerator, Sendable {
    private var state: UInt64
    /// The seed is stirred first. Without that, neighbouring seeds give the same numbers one step apart,
    /// and a thousand projects would mostly be the same one.
    init(_ seed: UInt64) { state = Dice.stirred(Dice.stirred(seed &+ 0x1234_5678_9ABC_DEF1) ^ 0x5851_F42D_4C95_7F2D) }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        return Dice.stirred(state)
    }

    private static func stirred(_ value: UInt64) -> UInt64 {
        var z = value
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func roll(_ count: Int) -> Int { Int(next() % UInt64(max(1, count))) }
    mutating func chance(_ percent: Int) -> Bool { roll(100) < percent }
    mutating func pick<T>(_ list: [T]) -> T { list[roll(list.count)] }
}

extension IdentityMaker {
    static func repeatable(_ seed: UInt64) -> IdentityMaker { IdentityMaker(Dice(seed)) }
}

/// Builds Word files by hand, piece by piece, without the exporter. All text in these tests was invented.
struct HandMadeFile {
    static let names = """
        xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" \
        xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" \
        xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" \
        xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" \
        xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture" \
        xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006" \
        xmlns:wps="http://schemas.microsoft.com/office/word/2010/wordprocessingShape" \
        xmlns:v="urn:schemas-microsoft-com:vml" xmlns:o="urn:schemas-microsoft-com:office:office" \
        xmlns:m="http://schemas.openxmlformats.org/officeDocument/2006/math"
        """

    /// The usual styles, named the way Word itself stores them.
    static let usualStyles = """
        <w:docDefaults><w:rPrDefault><w:rPr><w:lang w:val="en-US" w:eastAsia="en-US" w:bidi="ar-SA"/></w:rPr></w:rPrDefault></w:docDefaults>
        <w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>
        <w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/><w:basedOn w:val="Normal"/><w:pPr><w:outlineLvl w:val="0"/></w:pPr><w:rPr><w:b/></w:rPr></w:style>
        <w:style w:type="paragraph" w:styleId="Heading2"><w:name w:val="heading 2"/><w:basedOn w:val="Normal"/><w:pPr><w:outlineLvl w:val="1"/></w:pPr><w:rPr><w:b/></w:rPr></w:style>
        <w:style w:type="paragraph" w:styleId="Title"><w:name w:val="Title"/><w:basedOn w:val="Normal"/></w:style>
        <w:style w:type="paragraph" w:styleId="Caption"><w:name w:val="caption"/><w:basedOn w:val="Normal"/></w:style>
        <w:style w:type="paragraph" w:styleId="Quote"><w:name w:val="Quote"/><w:basedOn w:val="Normal"/><w:rPr><w:i/></w:rPr></w:style>
        <w:style w:type="paragraph" w:styleId="TOC1"><w:name w:val="toc 1"/><w:basedOn w:val="Normal"/></w:style>
        <w:style w:type="character" w:styleId="Hyperlink"><w:name w:val="Hyperlink"/><w:rPr><w:u w:val="single"/></w:rPr></w:style>
        """

    var body = ""
    var styles: String? = HandMadeFile.usualStyles
    var notes: String?
    var endnotes: String?
    var comments: String?
    var headers: [String] = []
    /// Id, type, target, and whether it leads outside.
    var links: [(String, String, String, Bool)] = []
    var noteLinks: [(String, String, String, Bool)] = []
    var files: [String: Data] = [:]
    var about: String?
    var names = HandMadeFile.names

    init(_ body: String = "") { self.body = body }

    var xml: String { "<w:document \(names)><w:body>\(body)<w:sectPr/></w:body></w:document>" }

    func data() throws -> Data {
        var zip = ZipWriter()
        func add(_ name: String, _ xml: String) throws { try zip.add(name, Data(xml.utf8)) }
        func relations(_ list: [(String, String, String, Bool)]) -> String {
            "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" + list.map {
                "<Relationship Id=\"\($0.0)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/\($0.1)\" Target=\"\($0.2)\"\($0.3 ? " TargetMode=\"External\"" : "")/>"
            }.joined() + "</Relationships>"
        }
        try add("[Content_Types].xml", "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"/>")
        try add("_rels/.rels", relations([("a", "officeDocument", "word/document.xml", false)]
            + (about == nil ? [] : [("b", "core-properties", "docProps/core.xml", false)])))
        if let about { try add("docProps/core.xml", about) }
        try add("word/document.xml", xml)
        var all = links
        for (name, root, content) in [
            ("styles", "styles", styles), ("footnotes", "footnotes", notes), ("endnotes", "endnotes", endnotes), ("comments", "comments", comments),
        ] {
            guard let content else { continue }
            try add("word/\(name).xml", "<w:\(root) \(names)>\(content)</w:\(root)>")
            all.append(("part-\(name)", name, "\(name).xml", false))
        }
        for (index, header) in headers.enumerated() {
            try add("word/header\(index).xml", "<w:hdr \(names)>\(header)</w:hdr>")
            all.append(("header\(index)", "header", "header\(index).xml", false))
        }
        try add("word/_rels/document.xml.rels", relations(all))
        if !noteLinks.isEmpty { try add("word/_rels/footnotes.xml.rels", relations(noteLinks)) }
        for (name, content) in files.sorted(by: { $0.key < $1.key }) { try zip.add(name, content) }
        return zip.finished()
    }

    func read() throws -> WordManuscript { try WordManuscript.read(data()) }

    /// Read, divided as suggested, and made into a project.
    func imported(form: FormID = .novel) throws -> WordImport {
        let manuscript = try read()
        var ids = IdentityMaker.repeatable(7)
        let result = try manuscript.makeProject(manuscript.structure(), form: form, ids: &ids)
        precondition(result.project.problems().isEmpty, "\(result.project.problems())")
        return result
    }
}

/// A paragraph of plain words.
func p(_ words: String, style: String? = nil, _ properties: String = "") -> String {
    let inside = (style.map { "<w:pStyle w:val=\"\($0)\"/>" } ?? "") + properties
    let run = words.isEmpty ? "" : r(words)
    return "<w:p>\(inside.isEmpty ? "" : "<w:pPr>\(inside)</w:pPr>")\(run)</w:p>"
}

func r(_ words: String, _ properties: String = "") -> String {
    "<w:r>\(properties.isEmpty ? "" : "<w:rPr>\(properties)</w:rPr>")<w:t xml:space=\"preserve\">\(XMLText.escaped(words))</w:t></w:r>"
}

func drawing(_ link: String, alternative: String = "", attribute: String = "r:embed") -> String {
    """
    <w:r><w:drawing><wp:inline><wp:extent cx="100" cy="100"/><wp:docPr id="1" name="Picture 1" descr="\(alternative)"/>\
    <a:graphic><a:graphicData><pic:pic><pic:blipFill><a:blip \(attribute)="\(link)"/></pic:blipFill></pic:pic></a:graphicData></a:graphic>\
    </wp:inline></w:drawing></w:r>
    """
}

/// Real pictures, drawn on the spot and different for every number.
enum TestPicture {
    static func image(_ number: Int, width: Int = 8, height: Int = 6) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )!
        context.setFillColor(red: Double(number * 37 % 256) / 255, green: Double(number * 91 % 256) / 255, blue: Double(number % 256) / 255, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    static func make(_ number: Int, type: UTType = .png, details: [CFString: Any]? = nil) -> Data {
        let output = NSMutableData()
        let target = CGImageDestinationCreateWithData(output, type.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(target, image(number), details as CFDictionary?)
        precondition(CGImageDestinationFinalize(target))
        return output as Data
    }

    /// Without the notes a Mac may add by itself, so it goes through an export byte for byte.
    static func plain(_ number: Int) -> Data {
        let data = make(number)
        return PictureDetails.removed(fromPNG: data) ?? data
    }
}

extension Project {
    /// Sections in reading order, without the ones that have no place.
    var inOrder: [ProjectSection] {
        [OutlineZone.front, .body, .back].flatMap { outline[$0] }.flatMap(\.everything).compactMap { sections[$0] }
    }
    var sceneTexts: [[String]] { inOrder.flatMap(\.scenes).map { $0.blocks.map(\.plainText) } }
    var titles: [String] { inOrder.map(\.title.string) }
    /// Every word anywhere in the text: titles, notes, captions, descriptions of pictures.
    var allWords: String {
        func words(_ blocks: [TextBlock]) -> String {
            blocks.flatMap(\.inlines).map { inline in
                switch inline {
                case .text(let text, _): text.string
                case .footnote(let note): " " + words(note.content) + " "
                case .picture(let picture): " " + picture.alternativeText.string + " " + words(picture.caption) + " "
                case .unknown: ""
                }
            }.joined() + " "
        }
        return sections.values.map { section in
            section.title.string + " " + section.blocks.map { words([$0]) }.joined(separator: " ")
                + " " + section.scenes.map(\.title.string).joined(separator: " ")
        }.joined(separator: " ")
    }
}

extension OutlineNode {
    var everything: [SectionID] { [section] + children.flatMap(\.everything) }
}

extension WordReport {
    var allWords: String { lines.flatMap(\.items).map(\.text).joined(separator: " ") }
    func texts(_ subject: Subject) -> [String] { self[subject]?.items.map(\.text) ?? [] }
}

import ProjectFile

enum AssetNames {
    private static let namer = ProjectPackage(project: Project(id: ProjectID(UUID())))
    static func name(of data: Data, type: String) -> AssetName {
        var copy = namer
        return try! copy.addPicture(data, fileExtension: type)
    }
}
