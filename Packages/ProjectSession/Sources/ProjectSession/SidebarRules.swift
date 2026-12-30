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

/// Whether there is room for the sidebar, and how much of it.
///
/// The page comes first: when it would get too tight to write in, the sidebar goes away, and it is back as soon as
/// both fit. What the author chose is never lost to a narrow window.
public struct SidebarFit: Hashable, Sendable {
    public static let least = 190.0, usual = 240.0, most = 380.0

    /// What the author chose by dragging.
    public var width: Double
    /// The author hid it, so more room does not bring it back.
    public private(set) var isHidden: Bool
    /// The author asked for it although there is no room. This lasts until there is.
    public private(set) var isShownAnyway = false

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

    /// The author asked for the sidebar.
    public mutating func show(in window: Double, page: Double) {
        isHidden = false
        isShownAnyway = window - page < Self.least
    }

    /// The author sent it away. In a window without room for it, that only undoes asking for it.
    public mutating func hide(in window: Double, page: Double) {
        if window - page >= Self.least { isHidden = true }
        isShownAnyway = false
    }
}
