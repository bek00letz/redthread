import Foundation
import ProjectModel

extension ContentsItem.ID {
    /// How a row is remembered between launches.
    var key: String {
        switch self {
        case .zone(let zone): zone.rawValue
        case .section(let id): id.description
        case .scene(let id, _): id.description
        }
    }
}

/// Which rows of the sidebar are open.
///
/// Scenes show only for the section being worked on, so a long book stays a short list. Everything else is open.
/// Whatever the author opened or closed by hand stays that way.
public struct Folding: Codable, Hashable, Sendable {
    private var closed: Set<String> = []
    private var opened: Set<String> = []

    public init() {}

    public func isOpen(_ item: ContentsItem, workingIn section: SectionID?) -> Bool {
        if closed.contains(item.id.key) { return false }
        if opened.contains(item.id.key) { return true }
        // A part has chapters in it, and those are always listed.
        let holdsOnlyScenes = item.children.allSatisfy { if case .scene = $0.id { true } else { false } }
        guard case .section(let id) = item.id, holdsOnlyScenes else { return true }
        return id == section
    }

    /// The author opened or closed a row.
    public mutating func choose(_ id: ContentsItem.ID, isOpen: Bool) {
        if isOpen {
            opened.insert(id.key)
            closed.remove(id.key)
        } else {
            closed.insert(id.key)
            opened.remove(id.key)
        }
    }
}

/// Whether there is room for the sidebar, and how much of it. The panel on the right follows the same rule, and `WindowFit`
/// has both.
///
/// The page comes first: when it would get too tight to write in, the sidebar goes away, and it is back as soon as
/// both fit. What the author chose is never lost to a narrow window.
public struct SidebarFit: Hashable, Sendable {
    public static let least = 190.0, usual = 240.0, most = 380.0
    /// The panel on the right holds text to read and to write, so it is a little wider.
    public static let usualInspector = 270.0

    /// What the author chose by dragging.
    public var width: Double
    /// The author hid it, so more room does not bring it back.
    public fileprivate(set) var isHidden: Bool
    /// The author asked for it although there is no room. This lasts until there is.
    public fileprivate(set) var isShownAnyway = false
    /// What `isHidden` was before the author asked for it where there is no room.
    private var wasHidden = false

    public init(width: Double = usual, isHidden: Bool = false) {
        self.width = min(max(width, Self.least), Self.most)
        self.isHidden = isHidden
    }

    /// How wide the sidebar is now, or nil when it is away.
    /// - Parameters:
    ///   - window: the width of the whole window.
    ///   - page: the least width in which the page is still comfortable.
    public mutating func fitted(in window: Double, page: Double) -> Double? {
        let room = window - page
        if room >= Self.least {
            isShownAnyway = false
            return isHidden ? nil : min(width, room)
        }
        return isShownAnyway ? Self.least : nil
    }

    /// The author asked for it.
    public mutating func show(in window: Double, page: Double) {
        wasHidden = isHidden
        isHidden = false
        isShownAnyway = window - page < Self.least
    }

    /// The author sent it away. In a window without room for it, that only undoes asking for it.
    public mutating func hide(in window: Double, page: Double) {
        if window - page >= Self.least { isHidden = true } else if isShownAnyway { isHidden = wasHidden }
        isShownAnyway = false
    }

    /// Something else was asked for, and there isn't room for both.
    mutating func giveWay() { isShownAnyway = false }
}

/// The room in a window: for the page, for both sides, which are the sidebar and the panel on the right, and for a second
/// page beside the first.
///
/// The page the author writes in comes first here too. Everything else is there if there is room for it, and what was asked
/// for last goes last. Nothing that had to go is closed: it is back as soon as there is room again.
public struct WindowFit: Hashable, Sendable {
    public enum Side: CaseIterable, Sendable { case sidebar, inspector }
    /// The line between two pages.
    public static let line = 1.0

    public private(set) var sidebar: SidebarFit
    public private(set) var inspector: SidebarFit
    private var last = Side.inspector
    /// The author opened a second page and hasn't closed it.
    public private(set) var wantsSecondPage: Bool
    /// Whether it had room when the window was last fitted.
    public private(set) var showsSecondPage = false
    /// The sides asked for after the second page. It goes before they do.
    private var newer: Set<Side> = []

    /// A side that is there for something else for a moment, and how things were before.
    private struct Lent: Hashable {
        var wasHidden: Bool, last: Side, newer: Set<Side>, wasOtherShownAnyway: Bool
        /// The author asked for the side itself, and the second page had to go for it.
        var isForAuthor = false
        /// The other side was lent before, and that loan knows how things were before both.
        var isSecond = false
    }
    /// Each side on its own, because a search can have one while something else has the other.
    private var lent: [Side: Lent] = [:]

    /// What is over as soon as the author says something new about the sides or the pages.
    private mutating func forgetAuthors() { lent = lent.filter { !$0.value.isForAuthor } }

    public init(
        sidebar: SidebarFit = SidebarFit(), inspector: SidebarFit = SidebarFit(width: SidebarFit.usualInspector, isHidden: true),
        wantsSecondPage: Bool = false
    ) {
        self.sidebar = sidebar
        self.inspector = inspector
        self.wantsSecondPage = false
        if wantsSecondPage { showSecondPage() }
    }

    public subscript(side: Side) -> SidebarFit {
        get { side == .sidebar ? sidebar : inspector }
        set { if side == .sidebar { sidebar = newValue } else { inspector = newValue } }
    }

    /// How wide each side is now. One that is away is missing. `showsSecondPage` says whether that page is there.
    /// - Parameter page: the least width in which one page is still comfortable.
    public mutating func fitted(in window: Double, page: Double) -> [Side: Double] {
        showsSecondPage = hasRoomForSecondPage(in: window, page: page)
        var page = page, last = last
        if showsSecondPage {
            page = Self.twoPages(page)
            // The panel on the right goes for it first, and then the sidebar, which is where pages are chosen.
            if newer.isEmpty { last = .sidebar }
            // With room for two pages there is room for one and a side, so nobody has to ask for a side "anyway" any more.
            for side in Side.allCases { self[side].giveWay() }
            forgetAuthors()
        }
        var widths: [Side: Double] = [:]
        guard !sidebar.isHidden, !inspector.isHidden else {
            for side in Side.allCases { widths[side] = self[side].fitted(in: window, page: page) }
            return widths
        }
        let other = Self.other(last)
        guard window - page >= SidebarFit.least * 2 else {
            self[other].giveWay()
            widths[last] = self[last].fitted(in: window, page: page)
            return widths
        }
        // What was there already keeps its width for as long as it can, so that opening one doesn't push the other about.
        widths[other] = self[other].fitted(in: window, page: page + SidebarFit.least)
        widths[last] = self[last].fitted(in: window, page: page + (widths[other] ?? 0))
        return widths
    }

    public mutating func show(_ side: Side, in window: Double, page: Double) {
        let before = Lent(
            wasHidden: self[side].isHidden, last: last, newer: newer,
            wasOtherShownAnyway: self[Self.other(side)].isShownAnyway, isForAuthor: true
        )
        let hadSecondPage = showsSecondPage
        lent[side] = nil
        forgetAuthors()
        last = side
        newer.insert(side)
        self[side].show(in: window, page: page)
        // The second page has to go for it. Sending the side away again is then no wish to do without it.
        if hadSecondPage, !hasRoomForSecondPage(in: window, page: page) { lent[side] = before }
    }

    public mutating func hide(_ side: Side, in window: Double, page: Double) {
        if let lent = lent[side], lent.isForAuthor {
            self.lent[side] = nil
            (last, newer) = (lent.last, lent.newer)
            if hasRoomForSecondPage(in: window, page: page) {
                self[side].isHidden = lent.wasHidden
                self[side].isShownAnyway = false
                return
            }
        }
        keep(side)
        newer.remove(side)
        self[side].hide(in: window, page: page)
    }

    /// Shows a side because something needs its place, such as a search. The author said nothing about the side itself, so
    /// `giveBack` leaves everything as it was.
    public mutating func lend(_ side: Side, in window: Double, page: Double) {
        var before = Lent(
            wasHidden: self[side].isHidden, last: last, newer: newer,
            wasOtherShownAnyway: self[Self.other(side)].isShownAnyway
        )
        show(side, in: window, page: page)
        before.isSecond = lent[Self.other(side)] != nil
        lent[side] = before
    }

    public mutating func giveBack(_ side: Side) {
        guard let lent = lent[side], !lent.isForAuthor else { return }
        self.lent[side] = nil
        let other = Self.other(side)
        // Whatever has the other one came later, and must not bring this one back when it goes.
        if self.lent[other]?.isSecond == true {
            if self.lent[other]?.last == side { self.lent[other]?.last = lent.last }
            self.lent[other]?.wasOtherShownAnyway = false
            self.lent[other]?.isSecond = false
        }
        self[side].isHidden = lent.wasHidden
        self[side].isShownAnyway = false
        if !lent.newer.contains(side) { newer.remove(side) }
        // The author asked for the other one in the meantime, so that is as they want it.
        guard last == side else { return }
        last = lent.last
        self[other].isShownAnyway = lent.wasOtherShownAnyway && !self[other].isHidden
    }

    /// Whether a side can stand beside one comfortable page, with the other one out of the way if need be.
    public static func hasRoomForSide(in window: Double, page: Double) -> Bool { window - page >= SidebarFit.least }

    /// The author wants the side itself now, so it stays.
    public mutating func keep(_ side: Side) { lent[side] = nil }

    /// What the author chose for a side, whoever has its place now.
    public func isHidden(_ side: Side) -> Bool {
        if let lent = lent[side], !lent.isForAuthor { lent.wasHidden } else { self[side].isHidden }
    }

    private static func other(_ side: Side) -> Side { side == .sidebar ? .inspector : .sidebar }

    // MARK: Two pages

    /// The least width for two comfortable pages.
    public static func twoPages(_ page: Double) -> Double { page * 2 + line }

    /// How wide the left one of two pages is. Neither gets less than it needs, whatever share the author gave it.
    public static func leftPage(in width: Double, share: Double, page: Double) -> Double {
        let room = max(0, width - line)
        if room < page * 2 { return (room / 2).rounded(.down) }
        return min(max((room * share).rounded(), page.rounded(.up)), room - page.rounded(.up))
    }

    /// The author opened a second page. Where it has no room even without the sides, nothing else changes.
    public mutating func showSecondPage() {
        wantsSecondPage = true
        newer = []
        forgetAuthors()
        for side in lent.keys { lent[side]?.newer = [] }
    }

    public mutating func hideSecondPage() {
        wantsSecondPage = false
        showsSecondPage = false
        newer = []
        forgetAuthors()
    }

    private func hasRoomForSecondPage(in window: Double, page: Double) -> Bool {
        let first = newer.count { !self[$0].isHidden }
        return wantsSecondPage && window - Self.twoPages(page) >= SidebarFit.least * Double(first)
    }
}
