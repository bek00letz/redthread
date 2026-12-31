import AppKit
import CoreGraphics
import ProjectEditor
import ProjectFile
import ProjectModel
import ProjectSession

/// The pictures and pages on the pinboard. They are read away from the main thread, when they are first seen.
@MainActor
final class PinPictures {
    enum Shown {
        case waiting
        case picture(NSImage)
        /// - Parameter count: how many pages the PDF has.
        case page(NSImage, of: Int)
        /// In words, why there is none.
        case gone(String)
    }

    /// A page of a PDF, or a picture.
    struct Name: Hashable, Sendable {
        let asset: AssetName
        var page: Int?
        /// In pixels.
        var longestEdge = PinPictures.edges[0]
    }

    private let shelf: Shelf<Name>
    private let counts = PageCounts()
    /// One is there now, or can't be read.
    var onArrival: () -> Void = {}

    /// The first is sharp enough for most pins on the board at twice their size. The others are for what the author made larger.
    nonisolated static let edges = [1000, 2000, 3000]

    init(_ session: ProjectSession) {
        let counts = counts
        shelf = Shelf { [weak session] in
            guard let package = session?.packageOfPictures else { return { _ in nil } }
            return { name in
                guard let data = try? package.picture(name.asset) else { return nil }
                guard let page = name.page else { return Shelf<Name>.picture(data, longestEdge: name.longestEdge) }
                guard let pdf = PDFPages(data) else { return nil }
                counts[name.asset] = pdf.count
                return pdf.picture(of: page, longestEdge: name.longestEdge).map { Shelf<Name>.Loaded($0, size: pdf.size(of: page)) }
            }
        }
        shelf.isRemoved = { [weak session] in session?.packageOfPictures.isRemoved($0.asset) == true }
        shelf.onArrival = { [weak self] _ in self?.onArrival() }
    }

    static func name(of content: Pin.Content) -> Name? {
        switch content {
        case .picture(let asset, _): Name(asset: asset)
        case .pdf(let asset, let page, _): Name(asset: asset, page: page)
        default: nil
        }
    }

    /// - Parameter size: how large it is on the board. While a sharper one is on its way, the one before stays.
    func shown(_ content: Pin.Content, at size: CGSize = .zero) -> Shown {
        guard var name = Self.name(of: content) else { return .waiting }
        func shown(_ image: NSImage) -> Shown { name.page == nil ? .picture(image) : .page(image, of: counts[name.asset] ?? 1) }
        let small = shelf.picture(ifThere: name), needed = 3 * max(size.width, size.height)
        name.longestEdge = Self.edges.first { CGFloat($0) >= needed } ?? Self.edges.last!
        switch shelf.state(of: name) {
        case .loading: return small.map(shown) ?? .waiting
        case .shown(let image, _): return shown(image)
        case .unreadable: return small.map(shown) ?? .gone(name.page == nil ? "This picture can’t be read" : "This PDF can’t be read")
        case .removed: return .gone("Removed to free up space")
        }
    }

    /// How many pages a PDF has. Nil until one of them was shown.
    func pages(_ asset: AssetName) -> Int? { counts[asset] }

    func keep(_ contents: [Pin.Content]) { shelf.keep(Set(contents.compactMap(Self.name))) }
}

private final class PageCounts: @unchecked Sendable {
    private let lock = NSLock()
    private var counts: [AssetName: Int] = [:]
    subscript(_ name: AssetName) -> Int? {
        get { lock.withLock { counts[name] } }
        set { lock.withLock { counts[name] = newValue } }
    }
}

/// The pages of a PDF, as pictures on white.
struct PDFPages {
    private let file: CGPDFDocument
    var count: Int { file.numberOfPages }

    /// Nil for what is no PDF, has no pages, or is locked.
    init?(_ data: Data) {
        guard data.starts(with: Array("%PDF".utf8)), let provider = CGDataProvider(data: data as CFData), let file = CGPDFDocument(provider),
              file.isUnlocked || file.unlockWithPassword(""), file.numberOfPages > 0 else { return nil }
        self.file = file
    }

    func size(of page: Int) -> CGSize {
        guard let page = self.page(page) else { return .zero }
        let box = page.getBoxRect(.cropBox).size
        return page.rotationAngle % 180 == 0 ? box : CGSize(width: box.height, height: box.width)
    }

    private func page(_ number: Int) -> CGPDFPage? { file.page(at: min(max(number, 1), count)) }

    func picture(of number: Int, longestEdge: Int) -> CGImage? {
        guard let page = page(number) else { return nil }
        let size = size(of: number), scale = CGFloat(longestEdge) / max(size.width, size.height, 1)
        let width = Int((size.width * scale).rounded()), height = Int((size.height * scale).rounded())
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        // `getDrawingTransform` only ever makes a page smaller, so the size is chosen here.
        context.scaleBy(x: CGFloat(width) / size.width, y: CGFloat(height) / size.height)
        context.concatenate(page.getDrawingTransform(.cropBox, rect: CGRect(origin: .zero, size: size), rotate: 0, preserveAspectRatio: true))
        context.drawPDFPage(page)
        return context.makeImage()
    }
}
