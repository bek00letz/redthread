import AppKit
import Testing
@testable import ProjectEditor

@Suite("Words that are cut off") @MainActor
struct CutLabelTests {
    private static let long = "A name of a good many words that will not fit into a narrow row whatever anybody does"

    private func label(_ words: String, lines: Int, width: CGFloat, whole: String? = nil) -> CutLabel {
        let label = lines == 1 ? CutLabel(labelWithString: words) : CutLabel(wrappingLabelWithString: words)
        if lines == 1 { label.lineBreakMode = .byTruncatingTail }
        label.maximumNumberOfLines = lines
        label.cell?.truncatesLastVisibleLine = true
        label.frame = NSRect(x: 0, y: 0, width: width, height: 16 * CGFloat(max(lines, 1)))
        label.whole = whole ?? words
        return label
    }

    @Test("Only those are said again when they are pointed at", arguments: [1, 2, 4])
    func onlyWhenCut(lines: Int) {
        #expect(label("Mika", lines: lines, width: 200).toolTip == nil)
        #expect(label(Self.long, lines: lines, width: 100).toolTip == Self.long)
        #expect(label(Self.long, lines: lines, width: 900).toolTip == nil)
        let label = label(Self.long, lines: lines, width: 100)
        label.setFrameSize(NSSize(width: 900, height: 60))
        #expect(label.toolTip == nil, "It has room now")
        label.setFrameSize(NSSize(width: 100, height: 60))
        #expect(label.toolTip == Self.long)
        label.stringValue = "Mika"
        label.whole = "Mika"
        #expect(label.toolTip == nil)
    }

    @Test("Another text is always said")
    func another() { #expect(label("red hair", lines: 2, width: 300, whole: "Mika had red hair.").toolTip == "Mika had red hair.") }
}
