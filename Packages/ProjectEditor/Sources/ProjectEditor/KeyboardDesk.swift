import AppKit

/// Gives the keyboard back to where the author was writing. Everything that can be closed ends here: popovers, panels,
/// bars, and what stands in the page's place for a while.
///
/// AppKit does only a part of it. A popover uses the keyboard of the window below it, and hands it back only if something
/// in the popover still has it. A field that is done with typing has let go of it by then, and a view that is taken out
/// of the window just drops it. Then nobody has the keyboard, and letters are lost. And a title that gets it back that
/// way has all its words selected, so the next letter would replace them.
///
/// It also sees to it that nobody types where they can't look. AppKit takes the keyboard from a view that is hidden, but a
/// list takes it once more when a click in it is done, also after the click has led to another page. What stands out of sight
/// counts as having nothing, so the keyboard goes to what is seen in its place before the next letter does.
@MainActor
public final class KeyboardDesk: NSObject {
    private weak var window: NSWindow?
    /// Holds everything the author writes in. An older version has a page too, but nobody writes there.
    private let area: NSView
    private let page: () -> NSView?
    private weak var last: (any PlaceToType)?
    /// Whoever had the keyboard last in the window itself, not in a popover. It can also be a list or a field.
    private weak var before: NSView?
    /// The pages and panels around that view, the nearest first. Once it is taken out of the window, nothing leads to them.
    private var around: [Around] = []
    /// The caret in a title. Its field selects everything when it gets the keyboard, and the others remember for themselves.
    private var selection: NSRange?
    /// The keyboard goes to the page only because nothing better is there. A note can be back in a moment, after a search
    /// that needed its room. Only when the author does something on the page is that where they write.
    private var isMakeshift = false
    private var following: NSKeyValueObservation?
    /// The keyboard went to a view of the window, from another one if there was one.
    public var onMove: (_ to: NSView, _ from: NSView?) -> Void = { _, _ in }

    /// - Parameter page: where the keyboard goes if the author wrote nowhere else, or that place is gone.
    public init(_ window: NSWindow, writingIn area: NSView, page: @escaping () -> NSView?) {
        self.window = window
        self.area = area
        self.page = page
        super.init()
        following = window.observe(\.firstResponder) { [weak self] _, _ in MainActor.assumeIsolated { self?.keyboardMoved() } }
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(popoverCloses), name: NSPopover.willCloseNotification, object: nil)
        center.addObserver(self, selector: #selector(selectionChanged), name: NSTextView.didChangeSelectionNotification, object: nil)
    }

    // MARK: Following the author

    private func keyboardMoved() {
        if let holder, holder.window === window {
            let earlier = before
            before = holder
            around = keepers(around: holder)
            onMove(holder, earlier)
        }
        if let place = holder as? any PlaceToType, isThere(place) {
            if !isMakeshift { writes(in: place) }
        } else if isNobodys {
            // Once whoever let go of it is done. Mostly it is on its way to somebody else.
            DispatchQueue.main.async { [weak self] in self?.neverNobodys() }
        }
    }

    private func writes(in place: any PlaceToType) {
        if place !== last { selection = nil }
        last = place
    }

    @objc private func selectionChanged(_ notification: Notification) {
        guard let text = notification.object as? NSTextView, text === window?.firstResponder,
              let place = holder as? any PlaceToType, isThere(place) else { return }
        writes(in: place)
        if text.isFieldEditor { selection = text.selectedRange() }
    }

    /// Before the popover is gone, so that the first letter after it already has somewhere to go.
    @objc private func popoverCloses(_ notification: Notification) {
        guard let popover = notification.object as? NSPopover, let window,
              let content = popover.contentViewController?.viewIfLoaded?.window, content.parent === window,
              isNobodys || holder?.window === content else { return }
        // From a list or a field of the window, it goes back there.
        if let before, before !== last, isThere(before) { window.makeFirstResponder(before) } else { findPlace() }
    }

    /// Where the author was in a part of the window they left.
    private final class Aside {
        weak var place: (any PlaceToType)?
        let selection: NSRange?
        init(_ place: any PlaceToType, _ selection: NSRange?) { (self.place, self.selection) = (place, selection) }
    }

    private let aside = NSMapTable<NSView, Aside>.weakToStrongObjects()

    /// The author no longer writes in there. What they do next is about somewhere else, so the keyboard goes there, until
    /// they come back.
    public func setAside(_ view: NSView) {
        // Where they were before that is no longer the last place.
        aside.removeObject(forKey: view)
        guard let last, last.isDescendant(of: view) else { return }
        aside.setObject(Aside(last, selection), forKey: view)
        self.last = nil
        selection = nil
    }

    /// The author is back in there, where they last were.
    /// - Returns: false if they were never there, or that place is gone.
    public func takeUp(_ view: NSView) -> Bool {
        guard let was = aside.object(forKey: view), let place = was.place, isThere(place) else { return false }
        aside.removeObject(forKey: view)
        (last, selection) = (place, was.selection)
        giveBack()
        return holder === place
    }

    public func isIn(_ view: NSView) -> Bool { isNobodys || holder?.isDescendant(of: view) == true }

    // MARK: Who has it

    /// The view with the keyboard. For a field that is the field, not the editor all fields share.
    public var holder: NSView? {
        guard let view = window?.firstResponder as? NSView else { return nil }
        if let editor = view as? NSTextView, editor.isFieldEditor { return editor.delegate as? NSView ?? view }
        return view
    }

    /// Whoever can't be seen doesn't count.
    private var isNobodys: Bool { holder.map { $0.window == nil || $0.isHiddenOrHasHiddenAncestor } ?? true }

    private func isThere(_ view: NSView) -> Bool {
        view.window != nil && view.window === window && view.isDescendant(of: area) && !view.isHiddenOrHasHiddenAncestor
    }

    /// An open popover answers Escape and the arrows, so it keeps the keyboard until it closes.
    private var hasPopover: Bool { window?.childWindows?.contains { $0.isVisible } == true }

    // MARK: Giving it back

    /// Asked before every key, so that no letter is lost, and none lands where nobody looks.
    public func neverNobodys() {
        guard isNobodys else { return }
        if !hasPopover { findPlace() }
        // Nothing here can have it now. A letter is better lost than written out of sight.
        if isNobodys, holder != nil { window?.makeFirstResponder(nil) }
    }

    /// Whoever had it last may be out of sight now, and with it went the keyboard. Then it stays with what is around, which
    /// knows what is seen there now. A field that only let go of it is done, and the author writes on where they were.
    private func findPlace() {
        if before.map({ $0.window !== window || $0.isHiddenOrHasHiddenAncestor }) ?? true {
            let nearest = around.lazy.compactMap(\.keeper).first { $0.viewIfLoaded.map { $0.window === self.window && !$0.isHiddenOrHasHiddenAncestor } ?? false }
            nearest?.focus()
            if nearest != nil, !isNobodys, holder?.window === window { return }
        }
        giveBack()
    }

    private struct Around { weak var keeper: (any KeyboardKeeper)? }

    private func keepers(around view: NSView) -> [Around] {
        sequence(first: view as NSResponder, next: \.nextResponder).compactMap { ($0 as? any KeyboardKeeper).map { Around(keeper: $0) } }
    }

    /// Something is about to go. If the author was in it, they write on where they were before.
    public func leave(_ view: NSView) { if isIn(view) { giveBack(from: view) } }

    /// - Parameter view: what is being left, which can't be where the keyboard goes.
    public func giveBack(from view: NSView? = nil) {
        let place = last.flatMap { place in isThere(place) && !(view.map(place.isDescendant) ?? false) ? place : nil }
        guard let window, let target = place ?? page(), isThere(target), holder !== target || isNobodys else { return }
        let selection = selection
        isMakeshift = place == nil
        window.makeFirstResponder(target)
        isMakeshift = false
        guard place != nil, let selection, let field = target as? NSTextField, let editor = field.currentEditor() else { return }
        let length = (editor.string as NSString).length, start = min(selection.location, length)
        editor.selectedRange = NSRange(location: start, length: min(selection.length, length - start))
    }
}
