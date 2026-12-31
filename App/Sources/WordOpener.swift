import AppKit
import ProjectSession
import UniformTypeIdentifiers
import WordFiles
import WordOpening

/// Every way to open a file ends here: the menu, the Dock, the Finder, the library. A project becomes a document as
/// usual. Anything else goes to `WordOpener`, which makes a book of it or says why it can't.
final class DocumentController: NSDocumentController {
    override func openDocument(
        withContentsOf url: URL, display: Bool, completionHandler: @escaping (NSDocument?, Bool, (any Error)?) -> Void
    ) {
        if url.pathExtension.lowercased() == Product.fileExtension.lowercased() {
            return super.openDocument(withContentsOf: url, display: display, completionHandler: completionHandler)
        }
        WordOpener.shared.open(url)
        // There is no document yet, and nothing went wrong. AppKit says nothing about this one.
        completionHandler(nil, false, CocoaError(.userCancelled))
    }

    override func beginOpenPanel(_ panel: NSOpenPanel, forTypes types: [String]?, completionHandler: @escaping (Int) -> Void) {
        panel.allowedContentTypes = OpenableFiles.projects + OpenableFiles.texts
        panel.message = "Choose a project, or a Word file to make a book from."
        super.beginOpenPanel(panel, forTypes: nil, completionHandler: completionHandler)
    }
}

/// What can be chosen or dropped to be opened.
enum OpenableFiles {
    static let word = UTType("org.openxmlformats.wordprocessingml.document") ?? .data
    static var projects: [UTType] { [UTType(Product.projectType)].compactMap { $0 } }

    private static let endings = ["docx", "docm", "dotx", "doc", "rtf", "rtfd", "odt", "pages", "gdoc", "scriv", "pdf", "txt", "md"]
    /// Word files, and what people have their books in instead. Those can't be opened, but choosing one says how to
    /// get a Word file out of it. In grey it would say nothing.
    static let texts = [word] + endings.compactMap { UTType(filenameExtension: $0) }

    static func isProject(_ url: URL) -> Bool { url.pathExtension.lowercased() == Product.fileExtension.lowercased() }
    static func isText(_ url: URL) -> Bool { endings.contains(url.pathExtension.lowercased()) }
}

/// Makes books from Word files, one file after the other. The files are only ever read.
final class WordOpener {
    static let shared = WordOpener()
    static let choiceKey = "OpeningWordFiles"

    /// What the author wants to happen each time.
    static var choice: OpeningChoice {
        get { UserDefaults.standard.string(forKey: choiceKey).flatMap(OpeningChoice.init) ?? .ask }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: choiceKey) }
    }

    private struct Waiting {
        let url: URL
        weak var window: NSWindow?
    }

    private var waiting: [Waiting] = []
    private var current: Waiting?
    private var windows: [LookOverWindowController] = []
    private var progress: ReadingWindow?
    private var whenIdle: (() -> Void)?

    var isBusy: Bool { current != nil || !windows.isEmpty }

    /// - Parameter window: the window it was asked for in, such as the library. It closes when the book opens.
    func open(_ url: URL, from window: NSWindow? = nil) {
        let isKnown = ([current].compactMap { $0 } + waiting).contains { $0.url == url }
        if isKnown { return }
        if let open = windows.first(where: { $0.url == url }) { return open.showWindow(nil) }
        waiting.append(Waiting(url: url, window: window))
        next()
    }

    /// Called once nothing is being opened any more, unless a book came of it.
    func afterwards(_ then: @escaping () -> Void) { whenIdle = then }

    private func next() {
        guard current == nil else { return }
        guard !waiting.isEmpty else {
            if !isBusy {
                whenIdle?()
                whenIdle = nil
            }
            return
        }
        let file = waiting.removeFirst()
        current = file
        read(file)
    }

    private func done() {
        current = nil
        next()
    }

    // MARK: Reading

    /// The file as it was read, and what the author's answers would make of it. All of it is ready before anything is asked.
    private nonisolated struct Found: Sendable {
        let file: ReadFile
        let books: [Bool?: NewBook]

        init(_ url: URL) throws {
            let file = try ReadFile(from: url)
            self.file = file
            let answers: [Bool?] = file.question == nil ? [nil] : [true, false]
            books = try Dictionary(uniqueKeysWithValues: answers.map { ($0, try file.book(blankLinesSeparate: $0)) })
        }
    }

    private func read(_ waiting: Waiting) {
        let url = waiting.url, name = url.deletingPathExtension().lastPathComponent
        let reading = Task.detached(priority: .userInitiated) { try Found(url) }
        var isGivenUp = false
        let progress = ReadingWindow(name) { [weak self] in
            // A file that comes from a slow drive can't be interrupted, so nobody waits for it.
            isGivenUp = true
            reading.cancel()
            self?.closeProgress()
            self?.done()
        }
        self.progress = progress
        progress.showSoon()
        Task {
            let result = await reading.result
            if isGivenUp { return }
            closeProgress()
            // Questions run the event loop themselves, and inside a task that would hold up every other one.
            RunLoop.main.perform { [self] in
                MainActor.assumeIsolated {
                    switch result {
                    case .success(let found): decide(found, waiting)
                    case .failure(let error): explain(error, name)
                    }
                }
            }
        }
    }

    private func closeProgress() {
        progress?.close()
        progress = nil
    }

    private func explain(_ error: any Error, _ name: String) {
        let words = WordFileError(error).words(for: name)
        NSApp.activate()
        words.show()
        done()
    }

    // MARK: Deciding

    private func decide(_ found: Found, _ waiting: Waiting) {
        var choice = Self.choice, answer = found.file.question?.suggestion
        if choice.asks(found.file.question) {
            let dialog = OpeningDialog(found.file, choice) { found.books[$0]?.summary }
            NSApp.activate()
            guard let decided = dialog.run() else { return done() }
            (choice, answer) = decided
        }
        guard let book = found.books[answer] else { return done() }
        if choice == .lookOver { lookOver(book, waiting) } else { start(book, waiting) }
    }

    private func start(_ book: NewBook, _ waiting: Waiting) {
        Task {
            do {
                try await make(book, waiting.window)
            } catch {
                RunLoop.main.perform { MainActor.assumeIsolated { Self.explanation(error).show() } }
            }
            done()
        }
    }

    private func make(_ book: NewBook, _ window: NSWindow?) async throws {
        let folders = Product.folders
        let opened = try await Task.detached(priority: .userInitiated) { try book.keep(in: folders) }.value
        whenIdle = nil
        AppDelegate.shared?.show(opened)
        window?.close()
    }

    private static func explanation(_ error: any Error) -> Explanation {
        Explanation("The book wasn’t made", (error as? CocoaError)?.code == .fileWriteOutOfSpace
            ? "The disk is full. Free some space and open the Word file again. It is unchanged."
            : "It couldn’t be written to this Mac. The Word file is unchanged, so you can open it again.")
    }

    // MARK: Looking it over first

    private func lookOver(_ book: NewBook, _ waiting: Waiting) {
        let window = LookOverWindowController(book, from: waiting.url)
        windows.append(window)
        window.onFinish = { [weak self, weak window] book in
            guard let self, let window else { return }
            window.lookOver.isBusy = true
            Task {
                do {
                    try await self.make(book, waiting.window)
                    window.close()
                } catch {
                    window.lookOver.isBusy = false
                    if let sheet = window.window { Self.explanation(error).show(on: sheet) }
                }
            }
        }
        window.onClose = { [weak self, weak window] in
            self?.windows.removeAll { $0 === window }
            self?.next()
        }
        window.showWindow(nil)
        done()
    }

    /// Quitting asks nothing. A book the author was arranging is made as it is now, and is there next time.
    /// - Returns: false if one could not be written. The app then stays, and those that were made are open.
    func keepForQuitting() -> Bool {
        var made: [(window: LookOverWindowController, book: OpenedProject)] = []
        for window in windows where window.lookOver.arrangement.isChanged {
            do {
                made.append((window, try window.arranged.keep(in: Product.folders)))
            } catch {
                for (window, book) in made {
                    AppDelegate.shared?.show(book)
                    window.close()
                }
                if let sheet = window.window { Self.explanation(error).show(on: sheet) }
                return false
            }
        }
        return true
    }
}

/// "12 chapters, 48,210 words", and what to do with them.
final class OpeningDialog: NSObject {
    private let alert = NSAlert()
    private let file: ReadFile
    private let choice: OpeningChoice
    private let summary: (Bool?) -> BookSummary?
    private var yes: NSButton?, no: NSButton?
    private let again = NSButton(checkboxWithTitle: "Don’t ask again", target: nil, action: nil)

    init(_ file: ReadFile, _ choice: OpeningChoice, _ summary: @escaping (Bool?) -> BookSummary?) {
        self.file = file
        self.choice = choice
        self.summary = summary
        super.init()
        if choice == .ask {
            alert.messageText = summary(file.question?.suggestion)?.title ?? file.name
            alert.addButton(withTitle: OpeningChoice.startWriting.name)
            let look = alert.addButton(withTitle: OpeningChoice.lookOver.name)
            look.keyEquivalent = "l"
            look.keyEquivalentModifierMask = .command
            look.toolTip = "See the chapters and scenes, and change them  ⌘L"
        } else {
            // What happens next was settled long ago. Only the text itself has a question.
            alert.messageText = "Do blank lines separate scenes in \(Quoted.name(file.name))?"
            alert.addButton(withTitle: choice.name)
        }
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1B}"
        again.toolTip = "Always do what you choose now. You can change it in Settings."
        // Under the question, because it is about the buttons and not about blank lines.
        alert.accessoryView = accessory([file.question.map(ask), choice == .ask ? again : nil].compactMap { $0 })
        showDetails()
    }

    /// For looking at it without asking anybody.
    var window: NSWindow {
        alert.layout()
        return alert.window
    }

    /// - Returns: what to do and the answer about blank lines, or nil if the author changed their mind.
    func run() -> (OpeningChoice, Bool?)? {
        // For whoever moves through buttons with the keyboard. Left alone, AppKit begins at Cancel.
        alert.layout()
        alert.window.initialFirstResponder = yes ?? alert.buttons.first
        let answer = alert.runModal(), blankLines = yes.map { $0.state == .on }
        if choice != .ask { return answer == .alertFirstButtonReturn ? (choice, blankLines) : nil }
        let decided: OpeningChoice
        switch answer {
        case .alertFirstButtonReturn: decided = .startWriting
        case .alertSecondButtonReturn: decided = .lookOver
        default: return nil
        }
        if again.state == .on { WordOpener.choice = decided }
        return (decided, blankLines)
    }

    private func showDetails() {
        guard choice == .ask else { return }
        let answer = yes.map { $0.state == .on }
        alert.informativeText = ["From \(Quoted.name(file.name)).", summary(answer)?.details].compactMap { $0 }.joined(separator: " ")
    }

    private static let width: CGFloat = 260

    private func accessory(_ views: [NSView]) -> NSView {
        let all = NSStackView(views: views)
        all.orientation = .vertical
        all.alignment = .leading
        all.spacing = 16
        all.translatesAutoresizingMaskIntoConstraints = false
        // An alert places its accessory by the frame.
        let back = NSView(frame: NSRect(x: 0, y: 0, width: Self.width, height: all.fittingSize.height))
        back.addSubview(all)
        NSLayoutConstraint.activate([
            all.topAnchor.constraint(equalTo: back.topAnchor), all.leadingAnchor.constraint(equalTo: back.leadingAnchor),
            all.widthAnchor.constraint(equalToConstant: Self.width),
        ])
        return back
    }

    private func ask(_ question: ReadFile.Question) -> NSView {
        func label(_ words: String, _ color: NSColor = .labelColor) -> NSTextField {
            let label = NSTextField(wrappingLabelWithString: words)
            label.font = .preferredFont(forTextStyle: .subheadline)
            label.textColor = color
            label.isSelectable = false
            label.maximumNumberOfLines = 3
            label.cell?.truncatesLastVisibleLine = true
            label.preferredMaxLayoutWidth = Self.width - 20
            return label
        }
        let example = NSStackView(views: [label(question.above), label("blank line", .secondaryLabelColor), label(question.below)])
        example.orientation = .vertical
        example.alignment = .leading
        example.spacing = 6
        example.edgeInsets = NSEdgeInsets(top: 8, left: 10, bottom: 8, right: 10)
        let box = ExampleView()
        example.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(example)
        NSLayoutConstraint.activate([
            example.topAnchor.constraint(equalTo: box.topAnchor), example.bottomAnchor.constraint(equalTo: box.bottomAnchor),
            example.leadingAnchor.constraint(equalTo: box.leadingAnchor), example.trailingAnchor.constraint(equalTo: box.trailingAnchor),
        ])
        let yes = NSButton(radioButtonWithTitle: "A new scene begins there", target: self, action: #selector(answer))
        let no = NSButton(radioButtonWithTitle: "It is only space", target: self, action: #selector(answer))
        yes.state = question.suggestion ? .on : .off
        no.state = question.suggestion ? .off : .on
        (self.yes, self.no) = (yes, no)
        let asks = NSTextField(labelWithString: "Do blank lines separate scenes?")
        asks.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        asks.isHidden = choice != .ask
        let all = NSStackView(views: [asks, box, yes, no])
        all.orientation = .vertical
        all.alignment = .leading
        all.spacing = 8
        box.widthAnchor.constraint(equalToConstant: Self.width).isActive = true
        return all
    }

    /// The number of scenes depends on the answer.
    @objc private func answer() { showDetails() }
}

/// The quiet box around a few lines from the text.
private final class ExampleView: NSView {
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.backgroundColor = NSColor.quaternarySystemFill.cgColor
        layer?.cornerRadius = 8
        layer?.cornerCurve = .continuous
    }
}

/// "Reading …", for files that take longer than a moment.
private final class ReadingWindow: NSWindowController {
    private let onCancel: () -> Void
    private var showing: Task<Void, any Error>?

    init(_ name: String, _ onCancel: @escaping () -> Void) {
        self.onCancel = onCancel
        let label = NSTextField(labelWithString: "Reading \(Quoted.name(name))…"), bar = NSProgressIndicator()
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        bar.isIndeterminate = true
        bar.style = .bar
        bar.setAccessibilityLabel(label.stringValue)
        let cancel = NSButton(title: "Cancel", target: nil, action: #selector(giveUp))
        cancel.keyEquivalent = "\u{1B}"
        let stack = NSStackView(views: [label, bar, cancel])
        stack.orientation = .vertical
        stack.alignment = .trailing
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        label.widthAnchor.constraint(equalToConstant: 320).isActive = true
        bar.widthAnchor.constraint(equalToConstant: 320).isActive = true
        let window = NSPanel(contentRect: NSRect(origin: .zero, size: stack.fittingSize), styleMask: [.titled], backing: .buffered, defer: true)
        window.title = "Opening a Word file"
        window.contentView = stack
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        super.init(window: window)
        cancel.target = self
        bar.startAnimation(nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// Most files are read before anyone could see it.
    func showSoon() {
        showing = Task { [weak self] in
            try await Task.sleep(for: .seconds(1))
            self?.window?.center()
            self?.showWindow(nil)
        }
    }

    override func close() {
        showing?.cancel()
        super.close()
    }

    @objc private func giveUp() { onCancel() }
}
