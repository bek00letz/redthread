import AppKit
import ProjectEditor
import ProjectModel

/// One line to fill in, in a small panel. Return and a click anywhere else keep it, Escape doesn't.
public final class WordsField: NSViewController, SmallPanelContent, KeyboardKeeper, NSTextFieldDelegate {
    private let heading: String, hint: String, refuses: (String) -> String?
    private var done: ((String?) -> Void)?
    public let field = NSTextField()
    /// Why the words can't be kept as they are.
    public let problem = NSTextField(wrappingLabelWithString: "")

    /// - Parameters:
    ///   - refuses: says in a sentence what is wrong with the words, or nil. Then Return keeps the panel open.
    ///   - done: called once, with nil if nothing is to change.
    public init(_ heading: String, _ words: String, hint: String, refuses: @escaping (String) -> String? = { _ in nil }, _ done: @escaping (String?) -> Void) {
        (self.heading, self.hint, self.refuses, self.done) = (heading, hint, refuses, done)
        super.init(nibName: nil, bundle: nil)
        field.stringValue = words
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    public override func loadView() {
        let label = NSTextField(wrappingLabelWithString: heading)
        label.font = .preferredFont(forTextStyle: .headline)
        label.isSelectable = false
        label.preferredMaxLayoutWidth = 240
        problem.font = .preferredFont(forTextStyle: .callout)
        problem.textColor = .secondaryLabelColor
        problem.isSelectable = false
        problem.preferredMaxLayoutWidth = 240
        problem.isHidden = true
        field.placeholderString = hint
        field.setAccessibilityLabel(heading)
        field.delegate = self
        field.lineBreakMode = .byTruncatingTail
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        let stack = NSStackView(views: [label, field, problem])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        field.widthAnchor.constraint(equalToConstant: 240).isActive = true
        view = stack
    }

    public func focus() { view.window?.makeFirstResponder(field) }

    private func finish(_ words: String?) {
        let done = self.done
        self.done = nil
        done?(words)
    }

    private var words: String { field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) }

    public func controlTextDidChange(_ notification: Notification) { problem.isHidden = true }

    public func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.insertNewline(_:)):
            guard let wrong = refuses(words) else { finish(words); break }
            problem.stringValue = wrong
            problem.isHidden = false
            NSAccessibility.post(element: field, notification: .announcementRequested, userInfo: [.announcement: wrong, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        case #selector(NSResponder.cancelOperation(_:)): finish(nil)
        default: return false
        }
        return true
    }

    public func panelIsGone() { finish(refuses(words) == nil ? words : nil) }
}

/// All the words of a clipping, to read and to copy.
final class ReadingPage: NSViewController, KeyboardKeeper {
    private let words: String, source: String

    init(_ words: String, _ source: String) {
        (self.words, self.source) = (words, source)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let scroll = NSTextView.scrollableTextView(), style = NSMutableParagraphStyle()
        style.lineSpacing = 4
        let all = NSMutableAttributedString(string: words, attributes: [.font: PageLook.font(15), .foregroundColor: NSColor.labelColor, .paragraphStyle: style])
        if !source.isEmpty {
            all.append(NSAttributedString(string: "\n\n\(source)", attributes: [.font: NSFont.preferredFont(forTextStyle: .callout), .foregroundColor: NSColor.secondaryLabelColor]))
        }
        guard let text = scroll.documentView as? NSTextView else { return }
        text.isEditable = false
        text.drawsBackground = false
        text.textContainerInset = NSSize(width: 16, height: 16)
        text.textStorage?.setAttributedString(all)
        text.setAccessibilityLabel("Clipping")
        scroll.drawsBackground = false
        scroll.autohidesScrollers = true
        let width: CGFloat = 340, high = all.boundingRect(with: CGSize(width: width - 42, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading]).height
        scroll.frame = NSRect(x: 0, y: 0, width: width, height: min(max(high.rounded(.up) + 36, 80), 440))
        preferredContentSize = scroll.frame.size
        view = scroll
    }

    /// To scroll and to copy, and so that Delete isn't about the clipping behind it.
    func focus() { view.window?.makeFirstResponder((view as? NSScrollView)?.documentView) }
}

/// A field that finds a name, and everybody and everything it can be below it. "Belongs to…" has those ticked it belongs to
/// already, and choosing them again takes that back.
public final class OwnerPage: NSViewController, KeyboardKeeper, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private let all: [SubjectChoice], chosen: Set<Subject>
    private var done: ((Subject?) -> Void)?
    private(set) var shown: [SubjectChoice]
    let field = NSSearchField(), table = NSTableView()
    private let nobody = NSTextField(labelWithString: "Nobody and nothing by that name")
    private let asking: String, spoken: String
    /// Takes the name of somebody who isn't in the list. Nil where it has to be one of them.
    private var add: ((String) -> Void)?
    /// What is typed, if it can be the name of somebody new.
    private(set) var new: String?
    private static let width: CGFloat = 280, rowHeight: CGFloat = 36

    /// - Parameters:
    ///   - asking: what the field says as long as nothing is typed.
    ///   - spoken: what is in the list.
    ///   - add: called instead of `done` with the name of somebody new, where that can be. It is the last line once something is typed.
    public init(
        _ choices: [SubjectChoice], chosen: Set<Subject> = [], asking: String = "Belongs to", spoken: String = "People, places and scenes", add: ((String) -> Void)? = nil,
        _ done: @escaping (Subject?) -> Void
    ) {
        (all, self.chosen, self.done, self.asking, self.spoken, self.add) = (choices, chosen, done, asking, spoken, add)
        shown = choices
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override public func loadView() {
        field.placeholderString = asking
        field.setAccessibilityLabel(asking)
        field.delegate = self
        field.sendsSearchStringImmediately = true
        let column = NSTableColumn(identifier: .init("name"))
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = Self.rowHeight
        table.style = .inset
        table.backgroundColor = .clear
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(choose)
        table.refusesFirstResponder = true
        table.setAccessibilityLabel(spoken)
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        nobody.textColor = .secondaryLabelColor
        nobody.isHidden = true
        view = NSView(frame: NSRect(x: 0, y: 0, width: Self.width, height: 320))
        for part in [field, scroll, nobody] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
        }
        NSLayoutConstraint.activate([
            view.widthAnchor.constraint(equalToConstant: Self.width),
            field.topAnchor.constraint(equalTo: view.topAnchor, constant: 12),
            field.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12), field.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            scroll.topAnchor.constraint(equalTo: field.bottomAnchor, constant: 4),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -4),
            // As high as the whole list needs, so nothing jumps while a name is being typed.
            scroll.heightAnchor.constraint(equalToConstant: min(CGFloat(max(all.count, 2)) * (Self.rowHeight + 2) + 20, 300)),
            nobody.centerXAnchor.constraint(equalTo: view.centerXAnchor), nobody.topAnchor.constraint(equalTo: scroll.topAnchor, constant: 24),
        ])
        find("")
    }

    public func focus() { view.window?.makeFirstResponder(field) }

    func find(_ words: String) {
        let words = words.trimmingCharacters(in: .whitespaces)
        shown = words.isEmpty ? all : all.filter { $0.look.name.localizedStandardContains(words) }
        new = add == nil || words.isEmpty || all.contains { $0.look.name.localizedCaseInsensitiveCompare(words) == .orderedSame } ? nil : words
        table.reloadData()
        nobody.stringValue = words.isEmpty && add != nil ? "Type a name" : "Nobody and nothing by that name"
        nobody.isHidden = count > 0
        pick(0)
    }

    private var count: Int { shown.count + (new == nil ? 0 : 1) }

    private func pick(_ row: Int) {
        guard (0..<count).contains(row) else { return }
        table.selectRowIndexes([row], byExtendingSelection: false)
        table.scrollRowToVisible(row)
    }

    private func finish(_ subject: Subject?) {
        let done = self.done
        (self.done, add) = (nil, nil)
        done?(subject)
    }

    @objc func choose() { take(table.clickedRow >= 0 ? table.clickedRow : table.selectedRow) }

    /// - Returns: false if there is no such line.
    @discardableResult
    private func take(_ row: Int) -> Bool {
        guard (0..<count).contains(row) else { return false }
        if shown.indices.contains(row) {
            finish(shown[row].id)
        } else if let new, let add {
            (done, self.add) = (nil, nil)
            add(new)
        }
        return true
    }

    public func controlTextDidChange(_ notification: Notification) { find(field.stringValue) }

    public func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.moveDown(_:)): pick(table.selectedRow + 1)
        case #selector(NSResponder.moveUp(_:)): pick(table.selectedRow - 1)
        case #selector(NSResponder.insertNewline(_:)): if !take(table.selectedRow) { NSSound.beep() }
        case #selector(NSResponder.cancelOperation(_:)) where field.stringValue.isEmpty: finish(nil)
        default: return false
        }
        return true
    }

    public func numberOfRows(in tableView: NSTableView) -> Int { count }

    public func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let cell = tableView.makeView(withIdentifier: SubjectCell.id, owner: nil) as? SubjectCell ?? SubjectCell()
        if shown.indices.contains(row) {
            cell.show(shown[row].look, isChosen: chosen.contains(shown[row].id))
        } else {
            cell.show(SubjectLook(name: new ?? "", kind: "Person", line: "Somebody new", icon: "person.badge.plus", color: .secondaryLabelColor), isChosen: false)
        }
        return cell
    }
}

/// The icon of a kind, the name, and what tells it from others.
private final class SubjectCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("Subject")
    private let icon = NSImageView(), name = CutLabel(labelWithString: ""), line = CutLabel(labelWithString: ""), tick = NSImageView()

    init() {
        super.init(frame: .zero)
        identifier = Self.id
        name.lineBreakMode = .byTruncatingTail
        line.font = .preferredFont(forTextStyle: .caption1)
        line.textColor = .secondaryLabelColor
        line.lineBreakMode = .byTruncatingTail
        tick.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: "Belongs to")
        textField = name
        let words = NSStackView(views: [name, line])
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 0
        for part in [icon, words, tick] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            addSubview(part)
        }
        for text in [name, line] { text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal) }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2), icon.centerYAnchor.constraint(equalTo: centerYAnchor), icon.widthAnchor.constraint(equalToConstant: 20),
            words.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6), words.centerYAnchor.constraint(equalTo: centerYAnchor),
            words.trailingAnchor.constraint(lessThanOrEqualTo: tick.leadingAnchor, constant: -6),
            tick.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2), tick.centerYAnchor.constraint(equalTo: centerYAnchor), tick.widthAnchor.constraint(equalToConstant: 16),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ look: SubjectLook, isChosen: Bool) {
        icon.image = NSImage(systemSymbolName: look.icon, accessibilityDescription: look.kind) ?? NSImage(systemSymbolName: "tag", accessibilityDescription: look.kind)
        name.stringValue = look.name
        line.stringValue = look.line
        line.isHidden = look.line.isEmpty
        tick.isHidden = !isChosen
        (name.whole, line.whole) = (look.name, look.line)
    }
}
