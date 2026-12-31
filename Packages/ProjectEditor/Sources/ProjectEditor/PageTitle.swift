import AppKit

/// The title above the text. It is an ordinary text field that looks like part of the page.
final class PageTitle: NSTextField {
    init() {
        super.init(frame: .zero)
        isBordered = false
        drawsBackground = false
        focusRingType = .none
        usesSingleLineMode = false
        maximumNumberOfLines = 0
        lineBreakMode = .byWordWrapping
        cell?.wraps = true
        cell?.isScrollable = false
        // Every letter goes into the project at once, so its undo is the only one.
        cell?.allowsUndo = false
        textColor = PageColor.text
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func dress(_ size: CGFloat) {
        font = PageLook.font(size, weight: .bold)
    }

    /// What the chapter is called while it has no title of its own. It has to be as easy to read as a title.
    func setName(_ name: String) {
        placeholderAttributedString = NSAttributedString(string: name, attributes: [
            .font: font ?? .systemFont(ofSize: 0), .foregroundColor: NSColor.secondaryLabelColor,
        ])
    }

    func height(for width: CGFloat) -> CGFloat {
        guard let cell else { return 0 }
        let bounds = NSRect(x: 0, y: 0, width: width, height: .greatestFiniteMagnitude)
        // An empty field would measure its placeholder's font, but not its wrapping.
        let measured = stringValue.isEmpty
            ? placeholderAttributedString?.boundingRect(
                with: NSSize(width: width - 4, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin]
            ).height ?? 0
            : cell.cellSize(forBounds: bounds).height
        return max(measured, cell.cellSize(forBounds: bounds).height).rounded(.up)
    }
}
