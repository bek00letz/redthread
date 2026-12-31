import AppKit
import CoreGraphics
import Foundation
import ImageIO
import PagePrinting
import PrintedPages
import ProjectModel

// Draws pages of an invented chapter into a folder, and measures a whole novel if there is one.
//     swift run -c release TryPages FOLDER [NOVEL.txt]

/// Sheets on a grey ground, next to each other.
func picture(_ pages: ArraySlice<PrintedPage>, of book: PrintedPages, to url: URL, scale: Double) {
    let size = book.design.size, room = 28.0, gap = book.design.isBound ? 0 : room
    let width = Double(pages.count) * (size.width + gap) - gap + 2 * room, height = size.height + 2 * room
    let context = CGContext(
        data: nil, width: Int(width * scale), height: Int(height * scale), bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.scaleBy(x: scale, y: scale)
    context.setFillColor(CGColor(gray: 0.9, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let drawing = PageDrawing(book)
    for (index, page) in pages.enumerated() {
        context.saveGState()
        context.translateBy(x: room + Double(index) * (size.width + gap), y: room)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.setShadow(offset: CGSize(width: 0, height: -2), blur: 10, color: CGColor(gray: 0, alpha: 0.18))
        context.fill(CGRect(x: 0, y: 0, width: size.width, height: size.height))
        context.setShadow(offset: .zero, blur: 0, color: nil)
        drawing.draw(page, in: context)
        context.restoreGState()
    }
    let file = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(file, context.makeImage()!, nil)
    CGImageDestinationFinalize(file)
}

/// The author's choice as it stands in the windows of macOS, on their ground.
@MainActor func pictureOfChoice(_ choice: PageChoice, _ place: PageChoiceView.Place, missing: String? = nil, isDark: Bool, to url: URL) {
    let view = PageChoiceView(choice, place)
    view.missing = missing
    view.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
    view.setFrameSize(view.fittingSize)
    view.layoutSubtreeIfNeeded()
    let size = view.bounds.size
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ) else { return }
    bitmap.size = size
    view.appearance?.performAsCurrentDrawingAppearance {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSColor.windowBackgroundColor.setFill()
        view.bounds.fill()
        NSGraphicsContext.restoreGraphicsState()
        view.cacheDisplay(in: view.bounds, to: bitmap)
    }
    try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
}

func memory() -> Int {
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    return usage.ru_maxrss / 1_048_576
}

guard CommandLine.arguments.count > 1 else { fatalError("Say which folder the pictures go to.") }
let folder = URL(filePath: CommandLine.arguments[1])
let chapter = try Sample.chapter()
for (name, design) in [("manuscript", PageDesign.manuscript(.a4)), ("book", .book(.a5))] {
    let book = try PrintedPages(chapter, design: design) { _ in throw CocoaError(.fileNoSuchFile) }, pages = book.pages
    print("\(name): \(pages.count) pages in \(book.font)", book.report.lines.map(\.sentence))
    try book.writePDF(to: folder.appending(path: "\(name).pdf"))
    let start = pages.lastIndex { $0.kind == .opening }!
    picture(pages[start...].prefix(design.isBound ? 1 : 2), of: book, to: folder.appending(path: "\(name)-1.png"), scale: 2)
    picture(design.isBound ? pages[(start + 1)...].prefix(2) : pages[..<1], of: book, to: folder.appending(path: "\(name)-2.png"), scale: 2)
}
let illustrated = try Illustrated(chapter)
for (name, design) in [("illustrated-manuscript", PageDesign.manuscript(.a4)), ("illustrated-book", .book(.a5))] {
    let book = try PrintedPages(illustrated.project, design: design, pictures: illustrated.picture), pages = book.pages
    print("\(name): \(pages.count) pages", book.report.lines.map(\.sentence))
    try book.writePDF(to: folder.appending(path: "\(name).pdf"))
    // As a reader sees them: the first page alone, and then two at a time.
    var first = 0
    while first < pages.count {
        let count = design.isBound ? (first == 0 ? 1 : 2) : 3
        picture(pages[first...].prefix(count), of: book, to: folder.appending(path: "\(name)-\(String(format: "%02d", first + 1)).png"), scale: design.isBound ? 1.6 : 1)
        first += count
    }
}
let lost = "One picture isn’t on the pages, because its file is missing or damaged."
for isDark in [false, true] {
    let end = isDark ? "-dark.png" : ".png"
    pictureOfChoice(PageChoice(.manuscript, .a4), .saving, isDark: isDark, to: folder.appending(path: "choice-1-pdf-manuscript\(end)"))
    pictureOfChoice(PageChoice(.book, .a5), .saving, isDark: isDark, to: folder.appending(path: "choice-2-pdf-book\(end)"))
    pictureOfChoice(PageChoice(.manuscript, .a4), .printing, isDark: isDark, to: folder.appending(path: "choice-3-print-manuscript\(end)"))
    pictureOfChoice(PageChoice(.book, .a5), .printing, missing: lost, isDark: isDark, to: folder.appending(path: "choice-4-print-book\(end)"))
}
if CommandLine.arguments.count > 2 {
    let novel = try Sample.novel(URL(filePath: CommandLine.arguments[2])), clock = ContinuousClock(), before = memory()
    for design in [PageDesign.manuscript(.a4), .book(.a5)] {
        var book: PrintedPages?
        let took = try clock.measure { book = try PrintedPages(novel, design: design) { _ in throw CocoaError(.fileNoSuchFile) } }
        let file = folder.appending(path: "novel.pdf"), wrote = try clock.measure { try book?.writePDF(to: file) }
        try FileManager.default.removeItem(at: file)
        print("novel: \(book!.pages.count) pages, laid out in \(took), written in \(wrote), at most \(memory()) MB, \(before) before")
    }
}
