import AppKit
import PrintedPages

/// One opening of the book: its sheets, the shadow below them, the fold between them and the line beside a paragraph.
@MainActor
final class OpeningLayer {
    let root = CALayer()
    private var papers: [(page: Int, side: Int, paper: CALayer, shade: CALayer)] = []
    private let shadow = CALayer(), fold = CAGradientLayer(), mark = CALayer()
    private(set) var marked: Int?

    init(_ pages: [(page: Int, side: Int)]) {
        fold.colors = [CGColor(gray: 0, alpha: 0.11), CGColor(gray: 0, alpha: 0)]
        (fold.startPoint, fold.endPoint) = (CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5))
        shadow.shadowRadius = 9
        shadow.shadowColor = CGColor(gray: 0, alpha: 1)
        root.addSublayer(shadow)
        for (page, side) in pages {
            let paper = CALayer(), shade = CALayer()
            paper.backgroundColor = CGColor(gray: 1, alpha: 1)
            paper.contentsGravity = .resize
            paper.minificationFilter = .trilinear
            shade.backgroundColor = CGColor(gray: 0, alpha: 1)
            root.addSublayer(paper)
            root.addSublayer(shade)
            papers.append((page, side, paper, shade))
        }
        root.addSublayer(fold)
        mark.cornerRadius = 1.25
        root.addSublayer(mark)
        mark.isHidden = true
    }

    func frame(of page: Int) -> CGRect? { papers.first { $0.page == page }?.paper.frame }
    func page(at point: CGPoint) -> Int? { papers.first { $0.paper.frame.contains(point) }?.page }

    /// Puts everything in its place. The root is as large as the opening.
    func arrange(_ fit: PageFit, isBound: Bool, _ appearance: NSAppearance) {
        let whole = CGMutablePath()
        for (_, side, paper, shade) in papers {
            paper.frame = CGRect(origin: CGPoint(x: CGFloat(side) * (fit.page.width + fit.gap), y: 0), size: fit.page)
            shade.frame = paper.frame
            shade.opacity = Float(ReadingColor.shade(appearance))
            whole.addRect(paper.frame)
        }
        shadow.shadowPath = whole
        shadow.shadowOpacity = ReadingColor.shadow(appearance)
        // The layer is flipped along with its view.
        shadow.shadowOffset = CGSize(width: 0, height: 1.5)
        // Only an open book has a fold. It falls on the right page, as light from the left would have it.
        let right = papers.first { $0.side == 1 }
        fold.isHidden = !isBound || !fit.inPairs || right == nil
        if let right { fold.frame = CGRect(x: right.paper.frame.minX, y: 0, width: fit.page.width * 0.04, height: fit.page.height) }
    }

    func show(_ images: PageImages?) {
        for (page, _, paper, _) in papers { if let image = images?[page] { paper.contents = image } }
    }

    /// - Parameter rows: from the top of the page, in points of the paper.
    func mark(_ page: Int, _ rows: ClosedRange<Double>, _ design: PageDesign, isRight: Bool, _ color: CGColor) {
        guard let paper = frame(of: page) else { return }
        let scale = paper.width / design.size.width
        // In the outer margin, as far from the words as a pencil would leave.
        let x = isRight ? design.margins.inner + design.textWidth + 12 : (design.isBound ? design.margins.outer : design.margins.inner) - 14.5
        mark.frame = CGRect(x: paper.minX + x * scale, y: rows.lowerBound * scale, width: 2.5, height: (rows.upperBound - rows.lowerBound) * scale)
        mark.backgroundColor = color
        mark.isHidden = false
        marked = page
    }

    func fadeMark(isMoving: Bool) {
        guard marked != nil else { return }
        marked = nil
        if isMoving {
            let fade = CABasicAnimation(keyPath: "opacity")
            (fade.fromValue, fade.toValue, fade.duration) = (1, 0, 0.35)
            mark.add(fade, forKey: "fade")
        }
        mark.opacity = 0
    }
}
