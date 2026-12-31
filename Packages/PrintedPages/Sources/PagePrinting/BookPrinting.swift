import AppKit
import PrintedPages
import ProjectModel

/// Prints a project: the pages, what macOS's print window shows of them, and the author's choice in that window.
///
/// The first pages are laid out before the window opens. While it is open, another kind, size or paper lays them out
/// again in the background, and the preview follows when they are there.
@MainActor public final class BookPrinting: NSObject {
    private let project: Project
    private let sheets: SheetsView
    let choices: ChoicesInPrintWindow
    public let info: NSPrintInfo

    /// - Parameter settings: the author's own, with the printer they usually take. They are copied, never changed.
    public init(_ project: Project, settings: NSPrintInfo = .shared, in region: Locale = .current) async throws {
        self.project = project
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
        let pages = try await PageMaker.shared.pages(of: project, design: choice.design(on: info.paper))
        sheets = SheetsView(project, choice, pages)
        choices = ChoicesInPrintWindow(PageChoiceView(choice, .printing))
        super.init()
        choices.form.missing = pages.report.losses
        choices.form.onChange = { [weak self] in self?.turn(to: $0) }
    }

    /// What the author chose in the end.
    public var choice: PageChoice { sheets.choice }
    /// What the pages lack.
    public var report: PageReport { sheets.pages.report }

    /// Ready to be shown on a window. Nothing appears by itself.
    public func operation() -> NSPrintOperation {
        let operation = NSPrintOperation(view: sheets, printInfo: info)
        operation.jobTitle = sheets.pages.title.isEmpty ? "Untitled" : sheets.pages.title
        operation.printPanel.options = [.showsCopies, .showsPageRange, .showsPaperSize, .showsPreview]
        operation.printPanel.addAccessoryController(choices)
        return operation
    }

    private func turn(to choice: PageChoice) {
        sheets.choice = choice
        let project = project, design = choice.design(on: (NSPrintOperation.current?.printInfo ?? info).paper)
        Task {
            guard let pages = try? await PageMaker.shared.pages(of: project, design: design), sheets.choice == choice else { return }
            if sheets.pages.design != design { sheets.pages = pages }
            choices.pagesChanged()
        }
    }
}

extension NSPrintInfo {
    var paper: PageDesign.Size { PageDesign.Size(width: paperSize.width, height: paperSize.height) }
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
final class SheetsView: NSView {
    private let project: Project
    var choice: PageChoice
    var pages: PrintedPages {
        didSet { drawing = PageDrawing(pages) }
    }
    private var drawing: PageDrawing
    private var paper = PageDesign.Size.a4

    init(_ project: Project, _ choice: PageChoice, _ pages: PrintedPages) {
        (self.project, self.choice, self.pages) = (project, choice, pages)
        drawing = PageDrawing(pages)
        super.init(frame: .zero)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Made in code") }

    /// A project without a word is one empty sheet.
    private var count: Int { max(1, pages.pages.count) }

    override func knowsPageRange(_ range: NSRangePointer) -> Bool {
        if let info = NSPrintOperation.current?.printInfo { paper = info.paper }
        // Print can be pressed before the pages in the background are ready, and what is printed has to be what was chosen.
        let design = choice.design(on: paper)
        if pages.design != design, let made = try? PrintedPages(project, design: design) { pages = made }
        range.pointee = NSRange(location: 1, length: count)
        setFrameSize(NSSize(width: paper.width, height: paper.height * Double(count)))
        return true
    }

    override func rectForPage(_ page: Int) -> NSRect {
        NSRect(x: 0, y: paper.height * Double(count - page), width: paper.width, height: paper.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let size = pages.design.size
        for (index, page) in pages.pages.enumerated() {
            let sheet = rectForPage(index + 1)
            guard sheet.insetBy(dx: 1, dy: 1).intersects(dirtyRect) else { continue }
            // A smaller page stands in the middle of its sheet. One that is too large for it shrinks.
            let scale = min(1, paper.width / size.width, paper.height / size.height)
            context.saveGState()
            context.translateBy(x: sheet.midX - size.width * scale / 2, y: sheet.midY - size.height * scale / 2)
            context.scaleBy(x: scale, y: scale)
            drawing.draw(page, in: context)
            context.restoreGState()
        }
    }
}
