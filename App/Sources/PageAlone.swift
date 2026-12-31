import Accessibility
import AppKit
import ProjectEditor
import ProjectSession

/// "Show only the page while writing" in the View menu: once the author types steadily, everything around the page fades
/// away, and it is back as soon as they turn to the app. `WritingAttention` knows when that is.
final class PageAlone: NSObject {
    /// For the whole app, remembered. Off until the author chooses it, and then nothing of this happens.
    static var isWanted: Bool {
        get { UserDefaults.standard.bool(forKey: "ShowsOnlyPage") }
        set { UserDefaults.standard.set(newValue, forKey: "ShowsOnlyPage") }
    }

    private let attention: WritingAttention
    private let surroundings = Surroundings()
    private weak var window: ProjectWindow?
    private weak var split: ProjectSplitController?
    private var following: [NSKeyValueObservation] = []

    /// - Parameter isNeeded: something is shown that has to stay in sight, such as words at risk.
    init(_ window: ProjectWindow, _ split: ProjectSplitController, isNeeded: @escaping () -> Bool) {
        attention = split.session.attention
        self.window = window
        self.split = split
        super.init()
        attention.needsApp = { [weak self] in isNeeded() || self?.isAppInUse ?? false }
        attention.observe(self) { [weak self] event in
            switch event {
            case .settled: if Self.isWanted { self?.fade() }
            // A rest is not a reason. Thinking for a moment would make everything flicker.
            case .turned: self?.surroundings.comeBack()
            // Once whoever waited for the rest is done.
            case .rested: DispatchQueue.main.async { self?.surroundings.hush() }
            case .began: break
            }
        }
        // Whoever starts one of them in the middle of a sentence needs the buttons at once.
        window.onKeyboardAccess = { [weak self] in self?.comeBack() }
        following = [
            NSWorkspace.shared.observe(\.isVoiceOverEnabled) { [weak self] _, _ in DispatchQueue.main.async { self?.comeBack() } },
            NSWorkspace.shared.observe(\.isSwitchControlEnabled) { [weak self] _, _ in DispatchQueue.main.async { self?.comeBack() } },
        ]
    }

    /// The app has something to say that can't wait.
    func comeBack() { if surroundings.isFaded { attention.turned() } }

    /// A click there only brings everything back.
    func isUnseen(_ event: NSEvent) -> Bool { surroundings.hides(event.locationInWindow, in: event.window) }

    private func fade() {
        guard let window, let split, let pages = split.pages else { return }
        // The buttons of the window with the toolbar around them, which has a window of its own in full screen.
        let bar = window.standardWindowButton(.closeButton)?.superview?.superview
        surroundings.fade(around: pages.papers, in: [split.view] + (bar.map { [$0] } ?? []), on: split.view)
    }

    /// Whether the author, or something that helps them, uses more than the page right now.
    private var isAppInUse: Bool {
        guard let window, let split else { return true }
        let workspace = NSWorkspace.shared
        if workspace.isVoiceOverEnabled || workspace.isSwitchControlEnabled || window.isAskedByKeyboardAccess { return true }
        // A popover or a panel. The one with the toolbar in full screen is no such thing.
        let toolbar = window.standardWindowButton(.closeButton)?.window
        if window.attachedSheet != nil || window.childWindows?.contains(where: { $0.isVisible && $0 !== toolbar }) == true { return true }
        // They write in a note, in a field or in a name in the sidebar.
        return !split.isOnPage(window.keyboard?.holder)
    }
}

extension ProjectWindow {
    /// Full Keyboard Access moves through the whole window without giving anything the keyboard, and nothing tells where
    /// it is. That it asks is the only sign of it.
    func noteWhoAsks() {
        guard !isAskedByKeyboardAccess, AccessibilityRequest.current?.technology == .fullKeyboardAccess else { return }
        isAskedByKeyboardAccess = true
        // Once it has its answer. It may have been switched on while everything was faded.
        DispatchQueue.main.async { [weak self] in self?.onKeyboardAccess() }
    }
}
