import AppKit

/// What tells one thing or thread on a board from another. Things and threads share these, so none is used twice.
public struct BoardID: Hashable, Sendable, Codable, ExpressibleByStringLiteral, CustomStringConvertible {
    public let name: String
    public init(_ name: String) { self.name = name }
    public init(_ uuid: UUID) { name = uuid.uuidString }
    public init(stringLiteral name: String) { self.name = name }
    public var description: String { name }
}

/// Everything on a board. The owner keeps it, and shows it again when something changed.
public struct BoardContents {
    /// From the back to the front.
    public var things: [BoardThing]
    /// Always behind the things. A thread to something that isn't there isn't shown.
    public var threads: [BoardThread]
    /// The things are in the order one reads them, which is then also the one in front. Otherwise they are read row by row.
    public var isInOrder = false

    public init(things: [BoardThing] = [], threads: [BoardThread] = []) {
        self.things = things
        self.threads = threads
    }
}

public struct BoardThing: Identifiable {
    public enum Face {
        case card(BoardCard)
        case drawing(BoardDrawing)
    }

    public let id: BoardID
    /// In points of the board, which grow to the right and down. At 100% they are points on the screen.
    public var frame: CGRect
    public var face: Face
    /// Stays where it is, whatever the owner says about the others.
    public var isFixed: Bool
    /// Nil for what always has the size it has.
    public var sizing: BoardSizing?
    /// It only goes up and down, as a row in a list does.
    public var staysInColumn = false

    public init(_ id: BoardID, frame: CGRect, _ face: Face, isFixed: Bool = false, sizing: BoardSizing? = nil) {
        self.id = id
        self.frame = frame
        self.face = face
        self.isFixed = isFixed
        self.sizing = sizing
    }

    var isDecoration: Bool { if case .drawing(let drawing) = face { drawing.isDecoration } else { false } }

    /// Whether it is drawn the same, wherever it is.
    func looksLike(_ other: BoardThing) -> Bool {
        guard frame.size == other.frame.size else { return false }
        return switch (face, other.face) {
        case (.card(let one), .card(let two)): one == two
        case (.drawing(let one), .drawing(let two)): one.version == two.version && one.color == two.color && one.icon == two.icon
        default: false
        }
    }

    /// What VoiceOver says, and what the pointer shows when the thing is too small to read.
    public var spokenName: String {
        switch face {
        case .card(let card): [card.name, card.kind, card.ended ?? card.detail].filter { !$0.isEmpty }.joined(separator: ", ")
        case .drawing(let drawing): drawing.name
        }
    }
}

/// A card in the colour of its kind. The icon and the name of the kind are on it, so nothing depends on colour.
public struct BoardCard: Equatable {
    public var name: String
    /// What to call them where the whole name has no room, such as a first name. Never made up: without one the name is cut off.
    public var shortName: String?
    public var detail: String
    /// The name of the kind, such as "Person".
    public var kind: String
    /// Whether the kind is written on it. Where all cards are of one kind it says nothing, and only VoiceOver says it.
    public var showsKind: Bool
    /// The kind's SF Symbol. One this Mac doesn't have is shown as a plain mark.
    public var icon: String
    /// The colour of the kind as it was chosen. What it takes to read the words on it is worked out here.
    public var color: NSColor
    /// When a person died, in words, such as "Died in chapter 14". It crosses the card out in red.
    public var ended: String?
    /// Someone implied and never named, who keeps an open place.
    public var isOpenPlace: Bool
    /// The colour of the line that belongs to it, as a short bar at its edge.
    public var mark: BoardThread.Style.Color?

    public init(
        _ name: String, shortName: String? = nil, detail: String = "", kind: String, showsKind: Bool = true, icon: String, color: NSColor, ended: String? = nil,
        isOpenPlace: Bool = false, mark: BoardThread.Style.Color? = nil
    ) {
        self.name = name
        self.shortName = shortName
        self.detail = detail
        self.kind = kind
        self.showsKind = showsKind
        self.icon = icon
        self.color = color
        self.ended = ended
        self.isOpenPlace = isOpenPlace
        self.mark = mark
    }

    /// Room for all three lines.
    public static let size = CGSize(width: 184, height: 76)
    /// Room for a card that doesn't say its kind, also with a name over two lines.
    public static let sizeWithoutKind = CGSize(width: 184, height: 58)
}

/// Anything that isn't a card, such as a picture or a clipping. It is drawn once and kept until its version changes.
public struct BoardDrawing {
    /// What VoiceOver says.
    public var name: String
    public var icon: String
    /// Stands for the drawing when it is too small to make out.
    public var color: NSColor
    public var version: AnyHashable
    /// What it is, for VoiceOver, such as "stop".
    public var kind = "card"
    /// It stays what it is from far away, and no plate with its icon takes its place. For what is small already, and for words in the open.
    public var isAlwaysDrawn = false
    /// Only words or a mark on the ground, such as a heading: the pointer goes through it, and VoiceOver hears of it elsewhere.
    public var isDecoration = false
    /// Draws into the current graphics context, in points of the board, from the top left. Expected to be quick.
    public var draw: @MainActor (CGRect) -> Void

    public init(_ name: String, icon: String, color: NSColor, version: AnyHashable, draw: @escaping @MainActor (CGRect) -> Void) {
        self.name = name
        self.icon = icon
        self.color = color
        self.version = version
        self.draw = draw
    }
}

public enum BoardSide: Hashable, Sendable, CaseIterable { case top, bottom, left, right }

public struct BoardThread: Identifiable, Equatable {
    public enum End: Hashable {
        /// - Parameter side: where it leaves the thing. Without one, the side that faces the other end.
        case thing(BoardID, side: BoardSide? = nil)
        /// It ties into nothing, and ends here.
        case loose(CGPoint)
        /// It hangs from another thread, the one between these two, as children do from their parents. It stays on that thread
        /// wherever the two are moved.
        case knot(in: BoardID, between: BoardID, BoardID)
    }

    public enum Shape: Hashable, Sendable, CaseIterable {
        case straight
        /// Like thread between two pins: it dips a little.
        case curved
        /// Across and down, with rounded corners. For a family tree and a subway map.
        case angled
    }

    public struct Style: Equatable {
        public enum Color: Hashable { case red, ink, own(NSColor) }
        public var color: Color
        public var width: CGFloat
        public var isDashed: Bool

        public init(_ color: Color, width: CGFloat, isDashed: Bool = false) {
            self.color = color
            self.width = width
            self.isDashed = isDashed
        }

        /// The red thread, from one pinned thing to another.
        public static var thread: Style { Style(.red, width: 2) }
        public static var family: Style { Style(.ink, width: 2) }
        /// A tie that isn't family.
        public static var tie: Style { Style(.ink, width: 1.5, isDashed: true) }
        public static var mainLine: Style { Style(.red, width: 6) }
        /// - Parameter color: one that can be seen as a line, not a pastel.
        public static func sideLine(_ color: NSColor) -> Style { Style(.own(color), width: 4) }
    }

    public let id: BoardID
    public var from: End
    public var to: End
    public var shape: Shape
    public var style: Style
    public var label: String?
    /// The words are always there as a whole for as long as names can be read. Where they have no room on the line, they stand
    /// above or below it. Otherwise they are cut off, and a loop stands for them where there is hardly any room.
    public var keepsWords: Bool
    /// What VoiceOver says. Without it: the names at both ends, and the label.
    public var name: String?
    /// The corners it goes round between its ends, for an owner who lays out the way, as on a subway map. Such a thread runs under
    /// whatever lies on it and has no gaps there, and a loose end of it is no open end.
    public var way: [CGPoint]
    /// A short bar across its end: here it stops.
    public var endsInBar: Bool

    public init(
        _ id: BoardID, from: End, to: End, shape: Shape = .curved, style: Style = .thread, label: String? = nil, keepsWords: Bool = false,
        name: String? = nil, way: [CGPoint] = [], endsInBar: Bool = false
    ) {
        self.id = id
        self.from = from
        self.to = to
        self.shape = shape
        self.style = style
        self.label = label
        self.keepsWords = keepsWords
        self.name = name
        self.way = way
        self.endsInBar = endsInBar
    }
}
