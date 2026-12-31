import AppKit
import ModelPages
import ProjectEditor
import SwiftUI
import WordOpening

/// The app's settings. As few as possible, on two pages: what belongs to files, and who reads along.
final class SettingsWindowController: NSWindowController {
    private let pages = SettingsPages()

    init() {
        let window = KeyOrderWindow(contentViewController: pages)
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        window.isRestorable = false
        super.init(window: window)
        window.center()
        NotificationCenter.default.addObserver(self, selector: #selector(cameToFront), name: NSWindow.didBecomeKeyNotification, object: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ page: SettingsPages.Page) {
        pages.selectedTabViewItemIndex = page.rawValue
        showWindow(nil)
    }

    func applyTextSize() { pages.applyTextSize() }

    /// Also when it was closed and is there again, or a book was read meanwhile.
    @objc private func cameToFront(_ notification: Notification) { pages.lookAgain() }

    override func cancelOperation(_ sender: Any?) { close() }
}

final class SettingsPages: NSTabViewController {
    enum Page: Int, CaseIterable { case general, models }

    private var models: NSHostingController<AnyView>?

    override func viewDidLoad() {
        super.viewDidLoad()
        tabStyle = .toolbar
        transitionOptions = []
        for page in Page.allCases {
            let host = switch page {
            case .general: NSHostingController(rootView: AnyView(GeneralSettings()))
            case .models: NSHostingController(rootView: modelsPage)
            }
            host.sizingOptions = .preferredContentSize
            if page == .models { models = host }
            let item = NSTabViewItem(viewController: host)
            (item.label, item.image) = switch page {
            case .general: ("General", NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil))
            case .models: ("Models", NSImage(systemSymbolName: "text.page.badge.magnifyingglass", accessibilityDescription: nil))
            }
            addTabViewItem(item)
        }
    }

    private var looks = 0
    private var modelsPage: AnyView { AnyView(ModelsSettings(OnlineParts.models, looks: looks).modifier(ModelPageSize())) }

    func applyTextSize() { models?.rootView = modelsPage }

    func lookAgain() {
        looks += 1
        applyTextSize()
    }

    override func tabView(_ tabView: NSTabView, didSelect item: NSTabViewItem?) {
        super.tabView(tabView, didSelect: item)
        follow()
    }

    override func preferredContentSizeDidChange(for controller: NSViewController) {
        super.preferredContentSizeDidChange(for: controller)
        follow()
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        follow()
    }

    /// The window has the name of its page, as in all settings on the Mac, and its size. Its title bar stays where it is.
    private func follow() {
        guard tabViewItems.indices.contains(selectedTabViewItemIndex) else { return }
        let page = tabViewItems[selectedTabViewItemIndex]
        title = page.label
        guard let window = view.window, let size = page.viewController?.preferredContentSize, size.width > 0, size.height > 0 else { return }
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        frame.origin = NSPoint(x: window.frame.midX - frame.width / 2, y: window.frame.maxY - frame.height)
        guard frame.size != window.frame.size else { return }
        window.setFrame(frame, display: true, animate: window.isVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }
}

struct GeneralSettings: View {
    @AppStorage(WordOpener.choiceKey) private var choice = OpeningChoice.ask

    var body: some View {
        Form {
            Picker("When opening a file from another app:", selection: $choice) {
                ForEach(OpeningChoice.allCases, id: \.self) { Text($0.name).tag($0) }
            }
            .pickerStyle(.radioGroup)
            Text("If blank lines could mean something in a file, you are always asked about them.")
                .font(.callout)
                .foregroundStyle(Color(nsColor: RowLook.quiet))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(24)
        .frame(width: 480)
    }
}
