import AppKit
import BoardSurface

/// Whose line it is, at the left edge, while the cards are out of sight. Only to be read: the pointer goes through it, and VoiceOver
/// has the cards.
final class NamesAtEdge: NSView {
    struct Name: Equatable { var text: String, color: NSColor }

    var names: [Name] = [] { didSet { if names != oldValue { needsDisplay = true } } }
    var textSize: CGFloat = 1 { didSet { needsDisplay = true } }
    private(set) var places: [CGFloat?] = []
    private var left: CGFloat = 0, top: CGFloat = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// - Parameter places: how far down each of them stands, or nil where the card can be seen.
    func show(at places: [CGFloat?], left: CGFloat, top: CGFloat) {
        guard self.places != places || self.left != left || self.top != top else { return }
        (self.places, self.left, self.top) = (places, left, top)
        needsDisplay = true
    }

    override func draw(_ dirty: NSRect) {
        let look = BoardLook(), font = NSFont.systemFont(ofSize: 11 * textSize, weight: .semibold), height = (18 * textSize).rounded()
        var drawnTo = top
        for (name, place) in zip(names, places) {
            // From far away the rows lie so close that not all names have room.
            guard let place, place - height / 2 >= drawnTo, place < bounds.maxY else { continue }
            let text = NSAttributedString(string: name.text, attributes: [.font: font, .foregroundColor: NSColor.labelColor]), width = min(text.size().width.rounded(.up), 140 * textSize)
            let box = CGRect(x: left, y: (place - height / 2).rounded(), width: width + 22, height: height), shape = NSBezierPath(roundedRect: box, xRadius: height / 2, yRadius: height / 2)
            look.groundColor.withAlphaComponent(0.94).setFill()
            shape.fill()
            look.ink.withAlphaComponent(0.25).setStroke()
            shape.stroke()
            name.color.setFill()
            NSBezierPath(roundedRect: CGRect(x: box.minX + 7, y: box.minY + 4, width: 4, height: height - 8), xRadius: 2, yRadius: 2).fill()
            text.draw(with: CGRect(x: box.minX + 15, y: box.midY - text.size().height / 2, width: width, height: height), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            drawnTo = box.maxY + 2
        }
    }
}
