import AppKit
import ProjectEditor
import ProjectModel

/// A part of the window that stands for somebody: their card in the panel, or "In my head" beside a scene. What is dropped on
/// it is pinned and belongs to them, and so does a pin that is let go there. It answers first, with a ring all around it.
public class TakingView: NSView {
    private let desk: PinboardDesk
    /// Whom it stands for now. Nil if nobody can have anything, such as someone the reading only suspects.
    public var subject: () -> Subject? = { nil }
    /// Something belongs to them now.
    public var onTaken: () -> Void = {}
    public var onProblem: (String) -> Void = { _ in }
    private let ring = Ring()
    public private(set) var isAnswering = false {
        didSet {
            guard isAnswering != oldValue else { return }
            Motion.fade(ring, to: isAnswering ? 1 : 0, 0.15)
            if isAnswering { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .drawCompleted) }
        }
    }

    public init(_ desk: PinboardDesk) {
        self.desk = desk
        super.init(frame: .zero)
        registerForDraggedTypes(desk.reader.types)
        ring.wantsLayer = true
        ring.alphaValue = 0
        ring.autoresizingMask = [.width, .height]
        addSubview(ring)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// The ring lies on top of whatever comes later.
    public override func didAddSubview(_ view: NSView) {
        super.didAddSubview(view)
        if view !== ring, subviews.last !== ring { addSubview(ring) }
    }

    public override func layout() {
        super.layout()
        ring.frame = bounds
    }

    /// What can be dropped here, for a view inside that passes it on.
    public var types: [NSPasteboard.PasteboardType] { desk.reader.types }
    public func bringsFile(_ drag: any NSDraggingInfo) -> Bool { desk.reader.bringsFile(drag.draggingPasteboard) }

    // MARK: Pins from the board

    /// - Parameter place: in the window. Nil when nothing is held any more.
    public func holds(_ pins: Set<PinID>, at place: CGPoint?) -> Bool {
        isAnswering = place.map { place in
            !isHiddenOrHasHiddenAncestor && bounds.intersection(visibleRect).contains(convert(place, from: nil)) && subject().map { desk.canGive(pins, to: $0) } == true
        } ?? false
        return isAnswering
    }

    public func take(_ pins: Set<PinID>) {
        guard let someone = subject() else { return }
        finish { try desk.give(pins, to: someone) }
    }

    private func finish(_ work: () throws -> Void) {
        isAnswering = false
        do { try work() } catch { return NSSound.beep() }
        desk.session.attention.turned()
        onTaken()
    }

    // MARK: What comes from elsewhere

    private func answer(to drag: any NSDraggingInfo) -> NSDragOperation {
        let board = drag.draggingPasteboard
        // Somebody from the book is no thing that could belong to somebody.
        guard desk.session.isEditable, subject() != nil, desk.reader.canRead(board), desk.reader.subject(on: board) == nil, drag.draggingSourceOperationMask.contains(.copy) else { return [] }
        return .copy
    }

    public override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let answer = answer(to: sender)
        isAnswering = !answer.isEmpty
        return answer
    }

    public override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation { isAnswering ? .copy : [] }
    public override func draggingExited(_ sender: (any NSDraggingInfo)?) { isAnswering = false }
    public override func draggingEnded(_ sender: any NSDraggingInfo) { isAnswering = false }

    public override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard !answer(to: sender).isEmpty, let someone = subject() else { return false }
        func pin(_ incoming: [Incoming]) -> Bool {
            guard !incoming.isEmpty else {
                onProblem(PinboardDesk.canOnlyPin)
                return false
            }
            finish { try desk.pin(incoming, belongingTo: someone) }
            return true
        }
        let incoming = desk.reader.read(sender.draggingPasteboard)
        if incoming.isEmpty, desk.reader.receive(sender.draggingPasteboard, { _ = pin($0) }) { return true }
        return pin(incoming)
    }

    private final class Ring: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func draw(_ dirty: NSRect) {
            PageColor.line.setStroke()
            let line = NSBezierPath(roundedRect: safeAreaRect.insetBy(dx: 5, dy: 5), xRadius: 10, yRadius: 10)
            line.lineWidth = 2.5
            line.stroke()
        }
    }
}
