import Foundation
import ImageIO
import PDFKit
import ProjectModel
import Testing
@testable import PrintedPages

/// The same numbers every time for the same seed.
struct Dice: RandomNumberGenerator, Sendable {
    private var state: UInt64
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

/// A book built piece by piece. All of its words were invented.
struct Book {
    var project: Project
    var ids = IdentityMaker(Dice(7))

    init(_ title: ExactString = "The salt road", author: ExactString = "A. Writer", language: LanguageTag = "en", form: FormID = .novel) {
        project = Project(id: ids.make(), title: title, author: author, language: language, form: form)
    }

    mutating func block(_ text: String, _ kind: BlockKind = .paragraph) -> TextBlock {
        TextBlock(header: BlockHeader(id: ids.make(), kind: kind), inlines: [.text(ExactString(text), .none)])
    }

    /// Each list of paragraphs is a scene.
    @discardableResult
    mutating func add(
        _ title: ExactString, _ role: SectionRole, in zone: OutlineZone = .body, inside parent: SectionID? = nil, _ scenes: [[TextBlock]]
    ) throws -> SectionID {
        let id = try project.addSection(role: role, title: title, in: zone, inside: parent, ids: &ids)
        let made = scenes.map { ProjectScene(id: ids.make(), blocks: $0) }
        try project.setSection(ProjectSection(header: #require(project.sections[id]).header, scenes: made))
        return id
    }

    @discardableResult
    mutating func add(_ title: ExactString, _ paragraphs: String...) throws -> SectionID {
        let blocks = paragraphs.map { block($0) }
        return try add(title, .chapter, [blocks])
    }
}

extension PrintedPages {
    /// For books without pictures.
    init(_ project: Project, design: PageDesign) throws { try self.init(project, design: design) { _ in throw CocoaError(.fileNoSuchFile) } }

    /// The first page with text in it.
    var first: PrintedPage { pages.first { $0.kind == .opening }! }

    /// What a page says, line by line, as somebody would copy it out.
    func lines(_ page: PrintedPage) -> [String] {
        page.lines.map { texts[$0.text].words($0.range) + ($0.endsInHyphen ? "-" : "") }
    }

    func edges(_ line: SetLine) -> (start: Double, end: Double) {
        let fonts = Fonts(design), made = fonts.line(fonts.attributed(texts[line.text]), line)
        return (line.x, line.x + Fonts.width(made))
    }
}

/// Pictures of nothing much.
enum Drawn {
    static func png(_ width: Int, _ height: Int) -> Data { data(width, height, "public.png", [:]) }

    /// A photo that says where it was taken.
    static func photo(_ width: Int, _ height: Int, turned: Bool = false) -> Data {
        data(width, height, "public.jpeg", [
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 12.5, kCGImagePropertyGPSLatitudeRef: "N"] as CFDictionary,
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: "SECRETPLACE"] as CFDictionary,
            kCGImagePropertyOrientation: turned ? 6 : 1,
        ])
    }

    private static func data(_ width: Int, _ height: Int, _ type: String, _ about: [CFString: Any]) -> Data {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )!
        context.setFillColor(CGColor(gray: 0.6, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(gray: 0.2, alpha: 1))
        context.fillEllipse(in: CGRect(x: width / 4, y: height / 4, width: width / 2, height: height / 2))
        let result = NSMutableData(), target = CGImageDestinationCreateWithData(result, type as CFString, 1, nil)!
        CGImageDestinationAddImage(target, context.makeImage()!, about as CFDictionary)
        CGImageDestinationFinalize(target)
        return result as Data
    }
}

/// Words to fill pages with.
enum Filler {
    private static let words = [
        "salt", "the", "a", "harbour", "of", "lantern", "and", "remembered", "tide", "ferry", "nobody", "in", "yesterday", "winter", "to", "considerable", "bell", "was",
        "it", "fog", "understanding", "rope", "with", "cold", "they", "stones", "unfortunately", "had", "quiet", "bread",
    ]
    static func sentence(_ dice: inout Dice, _ count: Int) -> String {
        let all = (0..<count).map { _ in dice.pick(words) }.joined(separator: " ")
        return all.prefix(1).uppercased() + all.dropFirst() + "."
    }
}
