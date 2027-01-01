import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession

/// A yellow note that is being written, on the board or on a card. It looks like the note that is drawn, with a line in
/// the accent around it, and what is written goes through the same editor as "In my head".
@MainActor
final class NotePaper: NSView {
    let editor: JottingEditor
    var strip: PinFace.Strip? { didSet { needsLayout = true; needsDisplay = true } }
    /// The accent around it says which one is being written, among others. Where there is only this one, nobody needs that.
    var isAlone = false { didSet { needsDisplay = true } }
    private let corner: CGFloat

    init(_ session: ProjectSession, _ clipboard: Clipboard, margin: NSSize = PinFace.noteMargin, corner: CGFloat = 12) {
        self.corner = corner
        editor = JottingEditor(session, clipboard: clipboard, margin: margin, ink: (PinFace.noteFont, PinColor.noteInk))
        super.init(frame: .zero)
        addSubview(editor.view)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        editor.view.frame = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height - (strip == nil ? 0 : PinFace.Strip.height))
    }

    override func draw(_ dirty: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds, xRadius: corner, yRadius: corner)
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        PinColor.note.setFill()
        bounds.fill()
        if let strip { PinFace.draw(strip, CGRect(x: 0, y: bounds.height - PinFace.Strip.height, width: bounds.width, height: PinFace.Strip.height)) }
        NSGraphicsContext.restoreGraphicsState()
        if isAlone { return PinFace.drawEdge(bounds) }
        PageColor.line.setStroke()
        let line = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.25, dy: 1.25), xRadius: corner - 1, yRadius: corner - 1)
        line.lineWidth = 2.5
        line.stroke()
    }
}
