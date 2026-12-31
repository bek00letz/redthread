import AppKit
import ProjectEditor
import WordFiles
import WordOpening

/// What didn't come across, to read and to copy. Its words exist nowhere else but here and in the file it came from.
final class LookOverReport: NSViewController {
    private let report: WordReport
    private let source: BookSource
    let text = NSTextView()

    init(_ report: WordReport, from source: BookSource) {
        self.report = report
        self.source = source
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        text.isEditable = false
        text.isRichText = true
        text.drawsBackground = false
        text.textContainerInset = NSSize(width: 15, height: 16)
        text.isVerticallyResizable = true
        text.autoresizingMask = .width
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        text.textContainer?.widthTracksTextView = true
        text.textStorage?.setAttributedString(Self.shown(report, from: source))
        text.setAccessibilityLabel("What didn’t come across")
        text.setAccessibilityIdentifier("LookOverReport")
        scroll.documentView = text
        let copy = NSButton(title: "Copy all", target: self, action: #selector(copyAll)), line = NSBox(), back = NSView()
        line.boxType = .separator
        copy.isHidden = report.chapters.isEmpty
        let note = NSTextField(wrappingLabelWithString: source.reportNote)
        note.font = .preferredFont(forTextStyle: .callout)
        note.textColor = RowLook.quiet
        note.isSelectable = false
        note.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        note.setContentHuggingPriority(.init(1), for: .horizontal)
        copy.setContentCompressionResistancePriority(.required, for: .horizontal)
        let foot = NSStackView(views: [note, copy])
        foot.spacing = 12
        foot.edgeInsets = NSEdgeInsets(top: 10, left: 20, bottom: 12, right: 20)
        for view in [scroll, line, foot] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            back.addSubview(view)
            view.leadingAnchor.constraint(equalTo: back.leadingAnchor).isActive = true
            view.trailingAnchor.constraint(equalTo: back.trailingAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: back.topAnchor), line.topAnchor.constraint(equalTo: scroll.bottomAnchor),
            foot.topAnchor.constraint(equalTo: line.bottomAnchor), foot.bottomAnchor.constraint(equalTo: back.bottomAnchor),
        ])
        view = back
    }

    private static func shown(_ report: WordReport, from source: BookSource) -> NSAttributedString {
        let all = NSMutableAttributedString()
        func add(_ words: String, _ font: NSFont, _ color: NSColor = .labelColor, indent: CGFloat = 0, before: CGFloat = 0) {
            let style = NSMutableParagraphStyle()
            style.firstLineHeadIndent = indent
            style.headIndent = indent
            style.paragraphSpacingBefore = before
            style.paragraphSpacing = 4
            if all.length > 0 { all.append(NSAttributedString(string: "\n")) }
            all.append(NSAttributedString(string: words, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style]))
        }
        if report.chapters.isEmpty {
            add(source.nothingLost, .preferredFont(forTextStyle: .title3))
            add(source.nothingToLookAt, .preferredFont(forTextStyle: .body), RowLook.quiet)
        }
        for chapter in report.chapters {
            let title = NSFont.preferredFont(forTextStyle: .title3)
            add(chapter.title, .systemFont(ofSize: title.pointSize, weight: .semibold), before: all.length > 0 ? 24 : 0)
            for line in chapter.lines {
                add(line.sentence, .preferredFont(forTextStyle: .body), before: 8)
                for item in line.items where !item.text.isEmpty {
                    let font = NSFont.preferredFont(forTextStyle: .callout)
                    add(item.words, font, indent: 20)
                    if let near = item.nearWords { all.append(NSAttributedString(string: " " + near, attributes: [.font: font, .foregroundColor: RowLook.quiet])) }
                }
            }
        }
        return all
    }

    @objc private func copyAll() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report.plainText, forType: .string)
        NSAccessibility.post(element: view.window ?? NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: "Copied", .priority: NSAccessibilityPriorityLevel.medium.rawValue,
        ])
    }
}
