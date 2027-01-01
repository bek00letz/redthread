import AppKit

/// A label in a row, which says the whole of its words when it is pointed at, but only where some of them are cut off. Said
/// again beside words that can be read, they would only cover the line below.
open class CutLabel: NSTextField {
    /// What pointing at it says. Anything else than its own words is always said.
    public var whole: String? { didSet { look() } }

    override open var stringValue: String { didSet { look() } }
    override open var attributedStringValue: NSAttributedString { didSet { look() } }

    override open func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        look()
    }

    private func look() {
        let tip = whole == stringValue && !isCut ? nil : whole
        if toolTip != tip { toolTip = tip }
    }

    /// Whether its words need more room than it has.
    public var isCut: Bool {
        guard let font, let cell, bounds.width > 0 else { return false }
        let lines = cell.wraps ? maximumNumberOfLines : 1, text = NSMutableAttributedString(attributedString: attributedStringValue)
        // The cell cuts words off in its own way, and measured like that they would always fit.
        text.removeAttribute(.paragraphStyle, range: NSRange(location: 0, length: text.length))
        func size(_ text: NSAttributedString, _ width: CGFloat) -> NSSize {
            text.boundingRect(with: NSSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading]).size
        }
        // What the cell keeps free at either side.
        let width = cell.titleRect(forBounds: bounds).width - 4
        if lines == 1 { return size(text, .greatestFiniteMagnitude).width > width + 0.5 }
        let line = size(NSAttributedString(string: "X", attributes: [.font: font]), width).height
        return lines > 0 && size(text, width).height > line * (CGFloat(lines) + 0.5)
    }
}
