import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession

/// The small upright mark of a label, in front of a name.
final class LabelMark: NSView {
    /// The room it takes in front of a name, with the gap between them.
    static let room: CGFloat = 10
    nonisolated private static let width: CGFloat = 3, height: CGFloat = 14

    var label: SceneLabel? {
        didSet {
            guard label != oldValue else { return }
            // Colour is never the only sign.
            toolTip = label?.name.string
            isHidden = label == nil
            needsDisplay = true
        }
    }

    /// What it has to stand out from.
    var background = RowLook.tint { didSet { if background != oldValue { needsDisplay = true } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        isHidden = true
        translatesAutoresizingMaskIntoConstraints = false
        // The name beside it says the label as well.
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let label else { return }
        Self.fill(label.color, in: bounds, on: background, effectiveAppearance)
    }

    nonisolated private static func fill(_ color: KindColor, in bounds: NSRect, on background: NSColor, _ appearance: NSAppearance) {
        color.mark(on: background, isHighContrast: appearance.isHighContrast).setFill()
        let height = min(bounds.height, Self.height)
        let bar = NSRect(x: 3, y: ((bounds.height - height) / 2).rounded(), width: width, height: height)
        NSBezierPath(roundedRect: bar, xRadius: width / 2, yRadius: width / 2).fill()
    }

    /// The same mark for a menu. The system draws it when it needs it, on any thread.
    static func image(_ color: KindColor) -> NSImage {
        NSImage(size: NSSize(width: 8, height: 16), flipped: false) { @Sendable bounds in
            fill(color, in: bounds, on: .windowBackgroundColor, NSAppearance.currentDrawing())
            return true
        }
    }
}

/// A label for a row, as a menu item carries it.
struct RowLabel {
    /// Nil for the rows selected, or the one the author is at.
    let row: ContentsItem.ID?
    /// Nil for none.
    let label: LabelID?
}
