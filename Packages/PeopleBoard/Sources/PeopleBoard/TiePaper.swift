import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession
import StoryReading

/// What a line on the board says, in a sentence, with the words of the book that say so and the way to them.
final class TiePaper: NSViewController, KeyboardKeeper {
    struct Place {
        let sentence: FoundSentence
        let chapter: String
        let passage: Passage
        let section: SectionID
    }

    struct Part {
        let sentence: String
        /// No words of the book say it.
        let isAuthors: Bool
        let places: [Place]
        /// What the author says with "That’s not right", as on the card. Nil where there is nothing to say no to.
        var no: FamilyAnswer?
    }

    static let width: CGFloat = 320, go = "Go to these words", no = "That’s not right"
    /// As many as can be read at a glance. The card has all of them.
    private static let most = 3
    let parts: [Part]
    private let onGo: (Place) -> Void, onNo: (FamilyAnswer) -> Void
    private(set) var buttons: [QuietButton] = []

    init(_ parts: [Part], onGo: @escaping (Place) -> Void, onNo: @escaping (FamilyAnswer) -> Void) {
        (self.parts, self.onGo, self.onNo) = (parts, onGo, onNo)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let stack = NSStackView(), inside = Self.width - 32
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 14, right: 16)
        func add(_ words: NSAttributedString, after gap: CGFloat? = nil) {
            let label = NSTextField(wrappingLabelWithString: "")
            label.attributedStringValue = words
            label.preferredMaxLayoutWidth = inside
            label.isSelectable = false
            if let gap, let last = stack.arrangedSubviews.last { stack.setCustomSpacing(gap, after: last) }
            stack.addArrangedSubview(label)
        }
        func line(_ words: String, _ font: NSFont, _ color: NSColor) -> NSAttributedString { NSAttributedString(string: words, attributes: [.font: font, .foregroundColor: color]) }
        func button(_ words: String, _ spoken: String, after gap: CGFloat? = nil, _ press: @escaping () -> Void) {
            let button = QuietButton(words)
            button.onPress = press
            button.setAccessibilityLabel(spoken)
            buttons.append(button)
            if let gap, let last = stack.arrangedSubviews.last { stack.setCustomSpacing(gap, after: last) }
            stack.addArrangedSubview(button)
            // Its words stand in line with the others. The frame it gets under the pointer reaches further.
            button.leadingAnchor.constraint(equalTo: stack.leadingAnchor, constant: 16 - QuietButton.edge).isActive = true
        }
        let small = NSFont.preferredFont(forTextStyle: .callout), body = NSFont.preferredFont(forTextStyle: .body)
        for (index, part) in parts.enumerated() {
            add(line(part.sentence, NSFontManager.shared.convert(body, toHaveTrait: .boldFontMask), .labelColor), after: index == 0 ? nil : 18)
            if part.places.isEmpty { add(line(part.isAuthors ? "You said so" : "The words were just changed", small, .secondaryLabelColor)) }
            for (number, place) in part.places.prefix(Self.most).enumerated() {
                add(Self.quote(place.sentence), after: number == 0 ? 8 : 14)
                add(line(place.chapter, small, .secondaryLabelColor))
                button(Self.go, "\(Self.go), \(place.chapter)") { [onGo] in onGo(place) }
            }
            let more = part.places.count - Self.most
            if more > 0 { add(line(more == 1 ? "And in 1 more place" : "And in \(more) more places", small, .secondaryLabelColor)) }
            // After what the book says, which comes first.
            if let no = part.no { button(Self.no, "\(Self.no): \(part.sentence)", after: part.places.isEmpty ? nil : 2) { [onNo] in onNo(no) } }
        }
        let size = CGSize(width: Self.width, height: stack.fittingSize.height), scroll = NSScrollView()
        stack.frame = CGRect(origin: .zero, size: size)
        scroll.documentView = Upright(stack)
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.frame = CGRect(x: 0, y: 0, width: size.width, height: min(size.height, 460))
        preferredContentSize = scroll.frame.size
        view = scroll
    }

    /// The author's sentence, with the words that say it as dark as the page and the rest a little quieter.
    private static func quote(_ sentence: FoundSentence) -> NSAttributedString {
        let style = NSMutableParagraphStyle(), font = PageLook.font(15)
        style.lineSpacing = 3
        let all = NSMutableAttributedString()
        for (words, color) in [("“\(sentence.before)", NSColor.secondaryLabelColor), (sentence.words, .labelColor), ("\(sentence.after)”", .secondaryLabelColor)] {
            all.append(NSAttributedString(string: words, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style]))
        }
        return all
    }

    func focus() { view.window?.makeFirstResponder(buttons.first) }

    /// Read from the top.
    private final class Upright: NSView {
        override var isFlipped: Bool { true }
        init(_ stack: NSView) {
            super.init(frame: stack.frame)
            addSubview(stack)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }
    }
}
