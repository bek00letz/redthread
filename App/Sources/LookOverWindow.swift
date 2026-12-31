import AppKit
import ProjectSession
import WordOpening

/// Looking over a book that isn't made yet.
final class LookOverWindowController: NSWindowController, NSWindowDelegate {
    let url: URL
    let lookOver: LookOverController
    private let book: NewBook
    private let toolbar: LookOverToolbar
    private var titleRoom: TitleRoom?
    var onFinish: (NewBook) -> Void = { _ in }
    var onClose: () -> Void = {}

    init(_ book: NewBook, from url: URL) {
        self.book = book
        self.url = url
        lookOver = LookOverController(
            Arrangement(book.project, findings: book.findings, folders: Product.folders), report: book.report, from: book.source
        )
        toolbar = LookOverToolbar(lookOver, finish: "Make the book", tip: "Make the book and start writing")
        let window = ProjectWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1000, height: 720), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: true
        )
        super.init(window: window)
        window.title = book.project.title.string
        window.contentViewController = lookOver
        window.toolbar = toolbar.make()
        window.toolbarStyle = .unified
        window.tabbingMode = .disallowed
        window.isRestorable = false
        window.minSize = NSSize(width: 380, height: 420)
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.delegate = self
        window.onStep = { [weak self] in self?.lookOver.step($0) }
        shouldCascadeWindows = false
        window.setContentSize(NSSize(width: 1000, height: 720))
        #if DEBUG
        if let size = Rehearsal.windowSize { window.setContentSize(size) }
        #endif
        if Self.remembersSize, window.setFrameUsingName("LookOver") {} else { window.center() }
        if Self.remembersSize { window.setFrameAutosaveName("LookOver") }
        window.layoutIfNeeded()
        titleRoom = TitleRoom(window)
        titleRoom?.update()
        lookOver.onFinish = { [weak self] in
            guard let self else { return }
            onFinish(arranged)
        }
        lookOver.onLeave = { [weak self] in self?.close() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    private static var remembersSize: Bool {
        #if DEBUG
        Rehearsal.windowSize == nil
        #else
        true
        #endif
    }

    /// The book as the author has it now.
    var arranged: NewBook { book.arranged(as: lookOver.arrangement.project) }

    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        lookOver.focus()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        lookOver.leave(sender)
        return false
    }

    func windowWillClose(_ notification: Notification) { onClose() }
}
