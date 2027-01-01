import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession

/// A new yellow note for somebody, written somewhere else than on the board. Its first letter pins it, and brings whoever it
/// belongs to into the book if they aren't yet, all in one undo. Without a letter there never was one.
public final class NewNoteView: NSView {
    /// The author is done, and said so with the keyboard.
    public var onLeave: () -> Void = {}
    /// Something can't be done, in words for the author.
    public var onProblem: (String) -> Void = { _ in }
    public private(set) var subject: Subject?
    /// Nil until the first letter.
    public private(set) var pin: PinID?
    private let desk: PinboardDesk
    let paper: NotePaper
    private let isOnCard: Bool
    private var name = ""
    /// The one that Undo took away. Redo brings it back, and it goes on in here.
    private var undone: PinID?

    public convenience init(_ desk: PinboardDesk, hint: String) {
        let paper = NotePaper(desk.session, desk.clipboard)
        paper.isAlone = true
        self.init(desk, on: paper, hint: hint)
    }

    /// - Parameter isOnCard: it stands on their card, which says already whose it is.
    init(_ desk: PinboardDesk, on paper: NotePaper, isOnCard: Bool = false, hint: String) {
        (self.desk, self.paper, self.isOnCard) = (desk, paper, isOnCard)
        super.init(frame: .zero)
        paper.editor.hint = hint
        paper.editor.onLeave = { [weak self] in self?.onLeave() }
        paper.editor.onLeftBehind = { [weak self] in self?.onProblem($0) }
        paper.editor.onNew = { [weak self] in
            guard let self, case .pin(let pin) = $0 else { return }
            (self.pin, undone) = (pin, nil)
        }
        paper.autoresizingMask = [.width, .height]
        addSubview(paper)
        desk.session.observe(self) { [weak self] _ in self?.follow() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// - Parameters:
    ///   - name: what this is, for someone who can't see it.
    ///   - pin: the note that was begun here before, if it is still there.
    public func begin(for subject: Subject, spoken name: String, goingOnIn pin: PinID? = nil) {
        end()
        self.pin = pin
        goOn(for: subject, spoken: name)
    }

    /// The same note goes on, and whoever it is about is called something else by now.
    public func goOn(for subject: Subject, spoken name: String) {
        (self.subject, self.name) = (subject, name)
        if !isOnCard { paper.strip = PinFace.Strip([desk.look(of: subject)].compactMap(\.self)) }
        paper.editor.beforeNew = { [weak desk] in try desk?.guide?.confirm(subject) }
        if let pin { paper.editor.show(.pin(pin), spoken: name) } else { showNew() }
    }

    private func showNew() {
        guard let subject else { return }
        paper.editor.show(.newPin(desk.placeForNote(), belongingTo: [subject]), spoken: name)
    }

    /// Undo can take the note away that is being written. The next letter makes a new one.
    private func follow() {
        func isThere(_ pin: PinID) -> Bool { desk.session.words(of: .pin(pin)) != nil }
        if let pin, !isThere(pin) {
            (self.pin, undone) = (nil, pin)
            showNew()
        } else if pin == nil, let undone, isThere(undone) {
            (self.pin, self.undone) = (undone, nil)
            paper.editor.show(.pin(undone), spoken: name)
        }
    }

    /// What was written stays on the board. A note without words goes away.
    public func end() {
        paper.editor.show(nil, spoken: "")
        desk.session.endRun()
        if let pin { try? desk.takeOffIfEmpty(pin) }
        (subject, pin, undone) = (nil, nil, nil)
    }

    public var placeToType: NSView { paper.editor.placeToType }
    public func focus() { paper.editor.focus() }

    /// What is written in it.
    public var words: String { pin.flatMap { desk.session.words(of: .pin($0)) }?.string ?? "" }

    /// For tests, and for whoever puts words there that the author typed.
    var page: NSTextView? { (paper.editor.view as? NSScrollView)?.documentView as? NSTextView }

    public override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        paper.frame = bounds
    }
}
