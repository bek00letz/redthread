import AppKit
import ProjectModel
import ProjectSession

/// What this is going to be, in one quiet line on a page that is still empty: a novel, a screenplay or a play. It goes
/// with the first letter, and the File menu has the same.
final class KindRow: NSView {
    private(set) var buttons: [QuietButton] = []
    private var forms: [FormID] = []
    /// While it goes it can't be pressed any more.
    var isOffered = false {
        didSet {
            guard isOffered != oldValue else { return }
            setAccessibilityHidden(!isOffered)
            Motion.fade(self, to: isOffered ? 1 : 0)
        }
    }

    func show(_ current: FormID, _ choose: @escaping (FormID) -> Void) {
        let choices = ProjectForm.choices(with: current)
        if choices != forms {
            forms = choices
            buttons.forEach { $0.removeFromSuperview() }
            buttons = choices.map { form in
                let button = QuietButton(SectionNames.name(of: form))
                // A click leaves the keyboard on the page.
                button.refusesFirstResponder = true
                button.setAccessibilityRole(.radioButton)
                button.onPress = { choose(form) }
                addSubview(button)
                return button
            }
            setAccessibilityElement(true)
            setAccessibilityRole(.radioGroup)
            setAccessibilityLabel(SectionNames.kindOfProject)
        }
        for (button, form) in zip(buttons, forms) {
            let isNew = button.isChosen != (form == current)
            button.isChosen = form == current
            button.setAccessibilityValue(form == current ? 1 : 0)
            if isNew, isOffered, let spoken = NSAccessibility.unignoredDescendant(of: button) { NSAccessibility.post(element: spoken, notification: .valueChanged) }
        }
    }

    override var isFlipped: Bool { true }

    /// The first word stands exactly below the text, and a narrow page has a line more.
    func fit(_ width: CGFloat) {
        var x: CGFloat = 0, y: CGFloat = 0
        for button in buttons {
            let size = button.intrinsicContentSize
            if x > 0, x + size.width > width + 2 * QuietButton.edge { (x, y) = (0, y + size.height) }
            button.frame = NSRect(origin: NSPoint(x: x, y: y), size: size)
            x += size.width
        }
        setFrameSize(NSSize(width: width + 2 * QuietButton.edge, height: y + QuietButton.height))
    }

    // Between the words is the page, for a click as for the eye.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let found = super.hitTest(point)
        return isOffered && found !== self ? found : nil
    }
}
