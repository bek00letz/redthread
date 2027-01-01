import CoreGraphics
import PrintedPages

/// What is seen at once: an open book with its first page alone on the right, two loose sheets beside each other, or a
/// single page where there is no room for two.
struct Openings: Equatable {
    /// How many pages the book has.
    var pages: Int
    var isBound: Bool
    var inPairs: Bool

    var count: Int {
        if !inPairs || pages == 0 { return pages }
        return isBound ? pages / 2 + 1 : (pages + 1) / 2
    }

    func opening(with page: Int) -> Int {
        inPairs ? (isBound ? (page + 1) / 2 : page / 2) : page
    }

    /// The pages of one opening, each with the side it is on. A page alone is on side 0 in a single column, and the first
    /// one of a bound book is on the right.
    func pages(in opening: Int) -> [(page: Int, side: Int)] {
        let first = inPairs ? opening * 2 - (isBound ? 1 : 0) : opening
        return (0..<(inPairs ? 2 : 1)).map { (first + $0, $0) }.filter { (0..<pages).contains($0.0) }
    }
}

/// How large pages are in the room there is. They always fit as a whole, so nobody scrolls inside a page.
struct PageFit: Equatable {
    var page: CGSize
    var inPairs: Bool
    /// Between two loose sheets. The pages of a book touch.
    var gap: CGFloat

    /// Larger than this, letters are not easier to read.
    private static let largest = 2.2
    /// Two pages may be this much smaller than one alone would be.
    private static let worthTwo = 0.8

    init(_ design: PageDesign, in room: CGSize, pixel: CGFloat) {
        let sheet = design.size, isNarrow = room.width < 560
        let width = room.width - (isNarrow ? 32 : 48), height = room.height - (isNarrow ? 32 : 40), gap: CGFloat = design.isBound ? 0 : 16
        func scale(_ count: CGFloat) -> CGFloat { min((width - gap * (count - 1)) / (sheet.width * count), height / sheet.height, Self.largest) }
        let one = max(scale(1), 0.05), two = max(scale(2), 0.05)
        inPairs = two >= one * Self.worthTwo
        self.gap = inPairs ? gap : 0
        let chosen = inPairs ? two : one
        // Whole pixels, or the letters blur.
        page = CGSize(width: max(1, (sheet.width * chosen / pixel).rounded(.down)) * pixel, height: max(1, (sheet.height * chosen / pixel).rounded(.down)) * pixel)
    }

    /// Two pages of a size that is given.
    init(page: CGSize, gap: CGFloat) { (self.page, inPairs, self.gap) = (page, true, gap) }

    var size: CGSize { CGSize(width: inPairs ? page.width * 2 + gap : page.width, height: page.height) }
    func scale(of design: PageDesign) -> CGFloat { page.width / design.size.width }
}
