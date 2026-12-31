import CoreGraphics
import Foundation
import ImageIO
import ProjectModel
import PrintedPages

/// A book with pictures, a dedication, a motto, a part and thanks. All of it is made up, and drawn here.
struct Illustrated {
    private(set) var project: Project
    private var files: [AssetName: Data] = [:]
    private var ids = IdentityMaker()

    var picture: PictureReader {
        { [files] name in
            guard let data = files[name] else { throw CocoaError(.fileNoSuchFile) }
            return data
        }
    }

    init(_ chapter: Project) throws {
        project = Project(id: ProjectID(UUID()), title: "The salt road", author: "Author")
        let harbour = add(Self.harbour(1600, 900)), map = add(Self.map(1200, 1700)), gull = add(Self.gull(240, 110))
        func block(_ words: String) -> TextBlock { TextBlock(id: ids.make(), text: ExactString(words)) }
        try add(.dedication, "", in: .front, [[block("For everyone who counted the rungs")]])
        try add(.epigraph, "", in: .front, [[
            TextBlock(id: ids.make(), kind: .epigraph, text: "Go out with the tide by all means, but take somebody’s supper with you, so that there is a reason to come back."),
            block("Saying from Marrow End"),
        ]])
        try add(.part, "The road", in: .body, [])
        guard let first = chapter.sections.values.first(where: { $0.title.string == "The crossing" }) else { return }
        var scenes = first.scenes.map(\.blocks).filter { !$0.isEmpty }
        scenes[0].insert(picture(harbour, "The harbour at low water", "Marrow End at low water, from the chapel."), at: 3)
        scenes[0].insert(picture(map, "A map of the road over the sands", "The road to Saint Orrin, as the pilots drew it.", .fullPage), at: 6)
        scenes[1].append(picture(gull, "A gull", nil, .ornament))
        try add(.chapter, "The crossing", in: .body, scenes)
        try add(.acknowledgements, "", in: .back, [[
            block("The tides in this book are wrong, and I am grateful to nobody in particular for having told me so in time."),
            block("Thanks also to the ninth rung."),
        ]])
    }

    private mutating func add(_ data: Data) -> AssetName {
        let name = AssetName(data: data, fileExtension: "png")!
        files[name] = data
        return name
    }

    private mutating func add(_ role: SectionRole, _ title: ExactString, in zone: OutlineZone, _ scenes: [[TextBlock]]) throws {
        let id = try project.addSection(role: role, title: title, in: zone, ids: &ids)
        try project.setSection(ProjectSection(header: project.sections[id]!.header, scenes: scenes.map { ProjectScene(id: ids.make(), blocks: $0) }))
    }

    private mutating func picture(_ name: AssetName, _ words: ExactString, _ caption: String?, _ placement: PicturePlacement = .inText) -> TextBlock {
        let caption = caption.map { [TextBlock(id: ids.make(), text: ExactString($0))] } ?? []
        let picture = Picture(id: ids.make(), asset: name, placement: placement, alternativeText: words, caption: caption)
        return TextBlock(header: BlockHeader(id: ids.make()), inlines: [.picture(picture)])
    }

    // MARK: Drawings

    private static func draw(_ width: Double, _ height: Double, paper: CGFloat? = 0.93, _ body: (CGContext) -> Void) -> Data {
        let context = CGContext(
            data: nil, width: Int(width), height: Int(height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        if let paper {
            context.setFillColor(CGColor(gray: paper, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        context.setLineCap(.round)
        body(context)
        let data = NSMutableData(), target = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(target, context.makeImage()!, nil)
        CGImageDestinationFinalize(target)
        return data as Data
    }

    private static func harbour(_ width: Double, _ height: Double) -> Data {
        draw(width, height, paper: 0.9) { context in
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fillEllipse(in: CGRect(x: width * 0.7, y: height * 0.62, width: 150, height: 150))
            for (line, gray) in [(0.42, 0.72), (0.3, 0.58), (0.16, 0.42)] {
                context.setFillColor(CGColor(gray: gray, alpha: 1))
                context.move(to: .zero)
                for x in stride(from: 0, through: width, by: 20) { context.addLine(to: CGPoint(x: x, y: height * line + sin(x / 130 + line * 40) * 26)) }
                context.addLine(to: CGPoint(x: width, y: 0))
                context.fillPath()
            }
            context.setStrokeColor(CGColor(gray: 0.15, alpha: 1))
            context.setLineWidth(9)
            for post in 0..<9 {
                let x = 180 + Double(post) * 150, size = 260 - Double(post) * 22
                context.move(to: CGPoint(x: x, y: height * 0.12 + Double(post) * 22))
                context.addLine(to: CGPoint(x: x, y: height * 0.12 + Double(post) * 22 + size))
            }
            context.strokePath()
        }
    }

    private static func map(_ width: Double, _ height: Double) -> Data {
        draw(width, height) { context in
            context.setFillColor(CGColor(gray: 0.78, alpha: 1))
            context.fillEllipse(in: CGRect(x: -500, y: -700, width: 1500, height: 1150))
            context.fillEllipse(in: CGRect(x: 760, y: 1270, width: 300, height: 220))
            context.setStrokeColor(CGColor(gray: 0.2, alpha: 1))
            context.setLineWidth(8)
            context.stroke(CGRect(x: 30, y: 30, width: width - 60, height: height - 60))
            context.setLineDash(phase: 0, lengths: [2, 34])
            context.setLineWidth(16)
            context.move(to: CGPoint(x: 520, y: 420))
            context.addCurve(to: CGPoint(x: 880, y: 1290), control1: CGPoint(x: 420, y: 800), control2: CGPoint(x: 960, y: 900))
            context.strokePath()
        }
    }

    private static func gull(_ width: Double, _ height: Double) -> Data {
        draw(width, height, paper: nil) { context in
            context.setStrokeColor(CGColor(gray: 0.1, alpha: 1))
            context.setLineWidth(9)
            context.move(to: CGPoint(x: 14, y: 60))
            context.addCurve(to: CGPoint(x: 120, y: 34), control1: CGPoint(x: 50, y: 110), control2: CGPoint(x: 100, y: 90))
            context.addCurve(to: CGPoint(x: 226, y: 60), control1: CGPoint(x: 140, y: 90), control2: CGPoint(x: 190, y: 110))
            context.strokePath()
        }
    }
}
