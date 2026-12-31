import CoreGraphics
import Foundation
import PrintedPages

/// Draws the pages of one book as pictures, on a thread of its own. What it needs for that belongs to it and goes with it.
actor PageInk {
    /// Nil once nobody looks at it any more.
    private var book: PrintedPages?
    private let queue = DispatchSerialQueue(label: "ReadingPages", qos: .userInitiated)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }
    /// One for each size in use: the pages, and the whole book in small.
    private var drawings: [(width: Int, drawing: PageDrawing)] = []

    init(_ book: PrintedPages) { self.book = book }

    /// Lets go of everything, here and not on the thread the author writes on.
    func close() { (book, drawings) = (nil, []) }

    private func drawing(_ width: Int, of book: PrintedPages) -> PageDrawing {
        if let known = drawings.first(where: { $0.width == width }) { return known.drawing }
        let made = PageDrawing(book, dots: Double(width) / book.design.size.width * 72)
        drawings = drawings.suffix(1) + [(width, made)]
        return made
    }

    /// A page on white. In the dark it is dimmed where it is shown.
    /// - Parameter width: in pixels.
    func picture(of index: Int, width: Int) -> CGImage? {
        guard let book, book.pages.indices.contains(index), width > 0 else { return nil }
        return autoreleasepool {
            let page = book.pages[index], size = book.design.size, scale = Double(width) / size.width, height = Int((size.height * scale).rounded())
            // Letters are only black, and take a quarter of the memory that way.
            let isGray = page.pictures.isEmpty
            guard let space = CGColorSpace(name: isGray ? CGColorSpace.genericGrayGamma2_2 : CGColorSpace.sRGB), let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: (isGray ? CGImageAlphaInfo.none : .noneSkipLast).rawValue
            ) else { return nil }
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.scaleBy(x: scale, y: scale)
            drawing(width, of: book).draw(page, in: context)
            return context.makeImage()
        }
    }

    /// The word at this place of a page, measured in points of the paper from its upper left corner.
    func word(at point: CGPoint, on index: Int) -> BookPlace? {
        guard let book, book.pages.indices.contains(index) else { return nil }
        return (drawings.last?.drawing ?? drawing(1000, of: book)).word(at: point, on: book.pages[index])
    }
}

/// The pictures of the pages that are wanted now, and no others.
@MainActor
final class PageImages {
    private let ink: PageInk
    private var made: [Int: (image: CGImage, width: Int)] = [:]
    private var wanted: [Int] = [], width = 0
    private var work: Task<Void, Never>?
    var onArrival: (Int) -> Void = { _ in }

    init(_ ink: PageInk) { self.ink = ink }
    deinit { work?.cancel() }

    subscript(page: Int) -> CGImage? { made[page]?.image }
    /// Pages of the right size. An older one stands in while a window is being resized.
    func isSharp(_ page: Int) -> Bool { made[page]?.width == width }
    var count: Int { made.count }

    /// - Parameters:
    ///   - pages: the most urgent first. What isn't among them is forgotten.
    ///   - width: in pixels.
    func want(_ pages: [Int], width: Int) {
        guard pages != wanted || width != self.width else { return }
        (wanted, self.width) = (pages, width)
        let keep = Set(pages)
        made = made.filter { keep.contains($0.key) }
        guard work == nil else { return }
        // One after the other, and each time whatever is most urgent then.
        work = Task { [weak self, ink] in
            while !Task.isCancelled, let next = self?.next {
                let image = await ink.picture(of: next.page, width: next.width)
                self?.arrived(image, next)
            }
            self?.work = nil
        }
    }

    private var next: (page: Int, width: Int)? { wanted.first { !isSharp($0) }.map { ($0, width) } }

    private func arrived(_ image: CGImage?, _ what: (page: Int, width: Int)) {
        guard let image, wanted.contains(what.page) else {
            // Drawing it again wouldn't help.
            if image == nil { wanted.removeAll { $0 == what.page } }
            return
        }
        made[what.page] = (image, what.width)
        onArrival(what.page)
    }
}
