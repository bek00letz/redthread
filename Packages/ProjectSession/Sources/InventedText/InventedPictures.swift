#if DEBUG || INVENTED_TEXT
import CoreGraphics
import Foundation
import ImageIO
import ProjectFile
import ProjectModel

extension InventedText {
    /// A project and the files of its pictures.
    public struct Illustrated: Sendable {
        public var project: Project
        public var pictures: [Data]
    }

    /// A chapter with footnotes, a picture with its caption, one whose file is gone, and something a newer version
    /// made. The chapter before it has a footnote too, so the numbers go on from there.
    public static func notesAndPictures() throws -> Illustrated {
        var ids = IdentityMaker(Dice(16))
        var project = Project(id: ids.make(), title: "The Salt Ferry")
        func note(_ words: ExactString) -> Inline {
            .footnote(Footnote(id: ids.make(), content: [TextBlock(id: ids.make(), text: words)]))
        }
        func block(_ inlines: Inline...) -> TextBlock { TextBlock(header: BlockHeader(id: ids.make()), inlines: inlines) }
        func add(_ title: ExactString, _ blocks: [TextBlock]) throws {
            let id = try project.addSection(role: .chapter, title: title, ids: &ids)
            guard let header = project.sections[id]?.header else { return }
            try project.setSection(ProjectSection(header: header, scenes: [ProjectScene(id: ids.make(), blocks: blocks)]))
        }
        let harbour = drawing(width: 1200, height: 640)
        guard let shown = AssetName(data: harbour, fileExtension: "png"), let gone = AssetName(data: Data("gone".utf8), fileExtension: "png")
        else { return Illustrated(project: project, pictures: []) }
        var newer = JSONObject()
        newer["type"] = "tide-table"
        newer["id"] = "6f1f0a52-3f0e-4f7e-9a53-0d6f0d1c7a11"
        try add("The ledger", [
            block(.text("The harbour kept two ledgers", .none), note("The second was found in 1931, under the stove."), .text(", and only one of them was true.", .none)),
        ])
        try add("The chart", [
            block(
                .text("The chart had been drawn from memory", .none), note("By whom, nobody has ever said."),
                .text(", and memory had moved the lighthouse a little to the left.", .none)
            ),
            block(.picture(Picture(
                id: ids.make(), asset: shown, alternativeText: "A small boat on a calm sea under a low sun",
                caption: [TextBlock(id: ids.make(), text: "The crossing, as it was remembered.")]
            ))),
            block(
                .text("Ansgar folded it along the old lines.", .none),
                note("They no longer met in the middle, which is how he knew it had been opened."),
                .text(" On the back there had once been a second drawing.", .none)
            ),
            block(.picture(Picture(id: ids.make(), asset: gone, alternativeText: "The second drawing"))),
            block(
                .text("Whatever stood beside it was not in his hand: ", .none),
                .unknown(newer),
                .text(" and then nothing more.", .none)
            ),
        ])
        return Illustrated(project: project, pictures: [harbour])
    }

    /// The same book as a file. Its older versions have two pictures the book lost since, one of them in both.
    public static func bookWithOlderPictures(now: Date = .now) throws -> ProjectPackage {
        let book = try notesAndPictures()
        var package = ProjectPackage(project: book.project), ids = IdentityMaker(Dice(61))
        for picture in book.pictures { _ = try package.addPicture(picture, fileExtension: "png") }
        guard let id = package.project.outline.all.last else { throw EditError.noSuchSection }
        // The picture whose file is gone would only be in the way here.
        for name in package.missingPictures() { try package.project.removePicture(name, ids: &ids) }
        let start = package.project
        let large = try package.addPicture(drawing(width: 1600, height: 1000), fileExtension: "png")
        let small = try package.addPicture(drawing(width: 480, height: 320), fileExtension: "png")
        func show(_ name: AssetName, _ caption: ExactString) throws {
            guard let section = package.project.sections[id], let scene = section.scenes.last else { throw EditError.noSuchSection }
            let picture = Inline.picture(Picture(id: ids.make(), asset: name, caption: [TextBlock(id: ids.make(), text: caption)]))
            let block = TextBlock(header: BlockHeader(id: ids.make()), inlines: [picture])
            try package.project.setSection(ProjectSection(
                header: section.header, opening: section.opening,
                scenes: section.scenes.dropLast() + [ProjectScene(header: scene.header, blocks: [block] + scene.blocks)]
            ))
        }
        try show(large, "The lighthouse, a little to the left.")
        _ = package.keepVersion(named: "First draft", at: now.addingTimeInterval(-9 * 86400), ids: &ids)
        try show(small, "The second drawing.")
        _ = package.keepVersion(named: "Before the trip to the coast", at: now.addingTimeInterval(-86400), ids: &ids)
        package.project = start
        return package
    }

    /// A boat on the sea, drawn here so that no picture has to be kept in the repository.
    public static func drawing(width: Int, height: Int) -> Data {
        let result = NSMutableData(), space = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return Data() }
        let w = CGFloat(width), h = CGFloat(height)
        func fill(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) { context.setFillColor(red: red, green: green, blue: blue, alpha: 1) }
        fill(0.93, 0.87, 0.82)
        context.fill(CGRect(x: 0, y: 0, width: w, height: h))
        fill(0.96, 0.72, 0.55)
        context.fillEllipse(in: CGRect(x: w * 0.64, y: h * 0.36, width: h * 0.3, height: h * 0.3))
        fill(0.45, 0.55, 0.66)
        context.fill(CGRect(x: 0, y: 0, width: w, height: h * 0.45))
        fill(0.22, 0.24, 0.32)
        context.move(to: CGPoint(x: w * 0.26, y: h * 0.42))
        for (x, y) in [(0.46, 0.42), (0.43, 0.34), (0.29, 0.34)] { context.addLine(to: CGPoint(x: w * x, y: h * y)) }
        context.fillPath()
        context.move(to: CGPoint(x: w * 0.36, y: h * 0.42))
        for (x, y) in [(0.36, 0.78), (0.44, 0.42)] { context.addLine(to: CGPoint(x: w * x, y: h * y)) }
        context.fillPath()
        guard let image = context.makeImage(), let target = CGImageDestinationCreateWithData(result, "public.png" as CFString, 1, nil)
        else { return Data() }
        CGImageDestinationAddImage(target, image, nil)
        CGImageDestinationFinalize(target)
        return result as Data
    }
}
#endif
