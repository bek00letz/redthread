import AppKit
import PrintedPages
import ProjectModel

/// Prints a project: the pages, what macOS's print window shows of them, and the author's choice in that window.
///
/// The first pages are laid out before the window opens. While it is open, another kind, size or paper lays them out
/// again in the background, and the preview follows when they are there. Once Print is pressed, the pages are drawn on
/// a thread of their own, and the author can write on.
@MainActor public final class BookPrinting: NSObject {
    private let project: Project, pictures: PictureReader
    private let sheets: SheetsView
    let choices: ChoicesInPrintWindow
    public let info: NSPrintInfo

    /// - Parameters:
    ///   - pictures: reads one of the project's.
    ///   - settings: the author's own, with the printer they usually take. They are copied, never changed.
    public init(
        _ project: Project, pictures: @escaping PictureReader, settings: NSPrintInfo = .shared, in region: Locale = .current
    ) async throws {
        (self.project, self.pictures) = (project, pictures)
        let choice = PageChoice(project, in: region)
        info = settings.copy() as? NSPrintInfo ?? NSPrintInfo()
        // The margins are the design's, and nothing is made to fit.
        for edge in [\NSPrintInfo.topMargin, \.bottomMargin, \.leftMargin, \.rightMargin] { info[keyPath: edge] = 0 }
        (info.horizontalPagination, info.verticalPagination) = (.clip, .clip)
        (info.isHorizontallyCentered, info.isVerticallyCentered) = (false, false)
        info.orientation = .portrait
        info.scalingFactor = 1
        if choice.kind == .manuscript {
            let size = choice.design.size
            info.paperSize = NSSize(width: size.width, height: size.height)
        }
        let pages = try await PageMaker.shared.pages(of: project, design: choice.design(on: info.paper), pictures: pictures)
        sheets = SheetsView(project, pictures, choice, pages)
        choices = ChoicesInPrintWindow(PageChoiceView(choice, .printing, in: region))
        super.init()
        choices.form.missing = pages.report.losses
        choices.form.onChange = { [weak self] in self?.turn(to: $0) }
    }

    /// What the author chose in the end.
    public var choice: PageChoice { sheets.choice }
    /// What the pages lack.
    public var report: PageReport { sheets.pages.report }

    /// Print was pressed, and the pages are on their way.
    public var onStart: () -> Void = {} { didSet { sheets.onStart = onStart } }
    private var finished: CheckedContinuation<Bool, Never>?

    /// Shows macOS's print window on a window of the app, and prints.
    /// - Parameter file: takes the pages instead, without a window or a printer. For rehearsals.
    /// - Returns: whether they were printed. Not if the author cancelled, or stopped it on the way.
    public func print(on window: NSWindow, into file: URL? = nil) async -> Bool {
        let operation = operation()
        if let file {
            operation.showsPrintPanel = false
            operation.printInfo.jobDisposition = .save
            operation.printInfo.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = file
        }
        return await withCheckedContinuation {
            finished = $0
            operation.runModal(for: window, delegate: self, didRun: #selector(didRun(_:success:info:)), contextInfo: nil)
        }
    }

    /// Told on the thread that printed.
    @objc private nonisolated func didRun(_ operation: NSPrintOperation, success: Bool, info: UnsafeMutableRawPointer?) {
        Task { @MainActor in
            finished?.resume(returning: success)
            finished = nil
        }
    }

    /// Ready to be shown on a window. Nothing appears by itself.
    func operation() -> NSPrintOperation {
        let operation = NSPrintOperation(view: sheets, printInfo: info)
        operation.jobTitle = sheets.pages.title.isEmpty ? "Untitled" : sheets.pages.title
        operation.printPanel.options = [.showsCopies, .showsPageRange, .showsPaperSize, .showsPreview]
        operation.printPanel.addAccessoryController(choices)
        // Whoever has pressed Print can write on, so nothing of macOS's may lie over the page either.
        operation.canSpawnSeparateThread = true
        operation.showsProgressPanel = false
        return operation
    }

    /// Nothing more goes to the printer.
    public func stop() { sheets.stop() }

    private func turn(to choice: PageChoice) {
        sheets.choice = choice
        let project = project, pictures = pictures, design = choice.design(on: (NSPrintOperation.current?.printInfo ?? info).paper)
        Task {
            guard let pages = try? await PageMaker.shared.pages(of: project, design: design, pictures: pictures), sheets.choice == choice else { return }
            sheets.show(pages)
            choices.pagesChanged()
        }
    }
}

extension NSPrintInfo {
    nonisolated var paper: PageDesign.Size { PageDesign.Size(width: paperSize.width, height: paperSize.height) }
}

/// The author's choice, among macOS's own in the print window.
final class ChoicesInPrintWindow: NSViewController, NSPrintPanelAccessorizing {
    let form: PageChoiceView
    /// Goes up when there is something else to see. The print window watches it.
    @objc dynamic private(set) var preview = 0

    init(_ form: PageChoiceView) {
        self.form = form
        super.init(nibName: nil, bundle: nil)
        title = "Pages"
        view = form
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Made in code") }

    func pagesChanged() { preview += 1 }

    func keyPathsForValuesAffectingPreview() -> Set<String> { ["preview"] }

    func localizedSummaryItems() -> [[NSPrintPanel.AccessorySummaryKey: String]] {
        var items = [[NSPrintPanel.AccessorySummaryKey.itemName: "Pages", .itemDescription: PageChoice.name(of: form.choice.kind)]]
        if form.choice.kind == .book { items.append([.itemName: "Size", .itemDescription: PageChoice.name(of: form.choice.size)]) }
        return items
    }
}

/// Every sheet of paper, one above the other, as macOS asks for them.
///
/// While the print window is open it asks on the main thread. What is printed is drawn on another one, so that the
/// author can write on. Nothing here needs the main thread, but for the size of the view.
final class SheetsView: NSView {
    /// What both threads need, one at a time.
    private final class Shared: @unchecked Sendable {
        private let lock = NSRecursiveLock()
        private let project: Project, pictures: PictureReader
        private var drawing: PageDrawing
        private(set) var paper = PageDesign.Size.a4, isStopped = false
        private var pages: PrintedPages, choice: PageChoice

        init(_ project: Project, _ pictures: @escaping PictureReader, _ choice: PageChoice, _ pages: PrintedPages) {
            (self.project, self.pictures, self.choice, self.pages) = (project, pictures, choice, pages)
            drawing = PageDrawing(pages)
        }

        func alone<T>(_ body: (Shared) throws -> T) rethrows -> T {
            lock.lock()
            defer { lock.unlock() }
            return try body(self)
        }

        var now: (pages: PrintedPages, choice: PageChoice) { alone { ($0.pages, $0.choice) } }
        func choose(_ choice: PageChoice) { alone { $0.choice = choice } }
        func stop() { alone { $0.isStopped = true } }

        func show(_ pages: PrintedPages) {
            alone {
                guard $0.pages.design != pages.design else { return }
                ($0.pages, $0.drawing) = (pages, PageDrawing(pages))
            }
        }

        /// Print can be pressed before the pages in the background are ready, and what is printed has to be what was chosen.
        func prepare(_ paper: PageDesign.Size) -> Int {
            alone {
                $0.paper = paper
                let design = $0.choice.design(on: paper)
                if $0.pages.design != design, let made = try? PrintedPages($0.project, design: design, pictures: $0.pictures) { $0.show(made) }
                return $0.count
            }
        }

        /// A project without a word is one empty sheet.
        private var count: Int { max(1, pages.pages.count) }

        func sheet(_ number: Int) -> NSRect {
            alone { NSRect(x: 0, y: $0.paper.height * Double($0.count - number), width: $0.paper.width, height: $0.paper.height) }
        }

        func draw(_ part: NSRect, in context: CGContext) {
            alone { mine in
                let size = mine.pages.design.size, paper = mine.paper
                for (index, page) in mine.pages.pages.enumerated() {
                    let sheet = mine.sheet(index + 1)
                    guard sheet.insetBy(dx: 1, dy: 1).intersects(part) else { continue }
                    // A smaller page stands in the middle of its sheet. One that is too large for it shrinks.
                    let scale = min(1, paper.width / size.width, paper.height / size.height)
                    context.saveGState()
                    context.translateBy(x: sheet.midX - size.width * scale / 2, y: sheet.midY - size.height * scale / 2)
                    context.scaleBy(x: scale, y: scale)
                    mine.drawing.draw(page, in: context)
                    context.restoreGState()
                }
            }
        }
    }

    private nonisolated let shared: Shared

    init(_ project: Project, _ pictures: @escaping PictureReader, _ choice: PageChoice, _ pages: PrintedPages) {
        shared = Shared(project, pictures, choice, pages)
        super.init(frame: .zero)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Made in code") }

    var choice: PageChoice {
        get { shared.now.choice }
        set { shared.choose(newValue) }
    }
    var pages: PrintedPages { shared.now.pages }
    func show(_ pages: PrintedPages) { shared.show(pages) }
    func stop() { shared.stop() }

    var onStart: () -> Void = {}

    /// What this thread prints with. AppKit says it belongs to the main thread and still asks for pages on another one,
    /// where Swift would not let anybody look at it.
    private nonisolated static var info: NSPrintInfo? {
        let operation = NSPrintOperation.perform(NSSelectorFromString("currentOperation"))?.takeUnretainedValue() as? NSObject
        return operation?.value(forKey: "printInfo") as? NSPrintInfo
    }

    nonisolated override func knowsPageRange(_ range: NSRangePointer) -> Bool {
        let paper = Self.info?.paper ?? shared.alone { $0.paper }, count = shared.prepare(paper)
        range.pointee = NSRange(location: 1, length: count)
        let size = NSSize(width: paper.width, height: paper.height * Double(count))
        if Thread.isMainThread {
            MainActor.assumeIsolated { setFrameSize(size) }
        } else {
            DispatchQueue.main.sync {
                if frame.size != size { setFrameSize(size) }
                onStart()
            }
        }
        return true
    }

    nonisolated override func rectForPage(_ page: Int) -> NSRect { shared.sheet(page) }

    /// A sheet lies on the paper from edge to edge. By itself AppKit moves it in by the strip this printer can't print on,
    /// and every margin would be wrong by that much.
    nonisolated override func locationOfPrintRect(_ rect: NSRect) -> NSPoint { .zero }

    nonisolated override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        if shared.alone({ $0.isStopped }) { Self.info?.jobDisposition = .cancel }
        shared.draw(dirtyRect, in: context)
    }
}
