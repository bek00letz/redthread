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

/// The room for both sides of a window: the sidebar, and the panel on the right.
///
/// The page comes first here too. Where there is room for only one of them, the one the author asked for last stays. The
/// other is not closed: it is back as soon as there is room again.
public struct WindowFit: Hashable, Sendable {
    public enum Side: CaseIterable, Sendable { case sidebar, inspector }

    public private(set) var sidebar: SidebarFit
    public private(set) var inspector: SidebarFit
    private var last = Side.inspector
    /// A side that is there for something else for a moment, and how things were before.
    private struct Lent: Hashable {
        var side: Side, wasHidden: Bool, last: Side, wasOtherShownAnyway: Bool
    }
    private var lent: Lent?

    public init(sidebar: SidebarFit = SidebarFit(), inspector: SidebarFit = SidebarFit(width: SidebarFit.usualInspector, isHidden: true)) {
        self.sidebar = sidebar
        self.inspector = inspector
    }

    public subscript(side: Side) -> SidebarFit {
        get { side == .sidebar ? sidebar : inspector }
        set { if side == .sidebar { sidebar = newValue } else { inspector = newValue } }
    }

    /// How wide each is now. One that is away is missing.
    public mutating func fitted(in window: Double, page: Double) -> [Side: Double] {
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
        keep(side)
        last = side
        self[side].show(in: window, page: page)
    }

    public mutating func hide(_ side: Side, in window: Double, page: Double) {
        keep(side)
        self[side].hide(in: window, page: page)
    }

    /// Shows a side because something needs its place, such as a search. The author said nothing about the side itself, so
    /// `giveBack` leaves everything as it was.
    public mutating func lend(_ side: Side, in window: Double, page: Double) {
        let before = Lent(side: side, wasHidden: self[side].isHidden, last: last, wasOtherShownAnyway: self[Self.other(side)].isShownAnyway)
        show(side, in: window, page: page)
        lent = before
    }

    public mutating func giveBack(_ side: Side) {
        guard let lent, lent.side == side else { return }
        self.lent = nil
        self[side].isHidden = lent.wasHidden
        self[side].isShownAnyway = false
        // The author asked for the other one in the meantime, so that is as they want it.
        guard last == side else { return }
        last = lent.last
        self[Self.other(side)].isShownAnyway = lent.wasOtherShownAnyway
    }

    /// The author wants the side itself now, so it stays.
    public mutating func keep(_ side: Side) { if lent?.side == side { lent = nil } }

    /// What the author chose for a side, whoever has its place now.
    public func isHidden(_ side: Side) -> Bool { lent?.side == side ? lent!.wasHidden : self[side].isHidden }

    private static func other(_ side: Side) -> Side { side == .sidebar ? .inspector : .sidebar }
}
