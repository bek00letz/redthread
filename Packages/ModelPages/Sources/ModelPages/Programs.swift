import Foundation
import OnlineModels

/// What the app may do about programs on this Mac that have models: see whether one is there, and open it when the author says so.
/// The app hands in the real one. Without it nothing on this Mac is looked for.
@MainActor public struct Programs {
    let isThere: (Service.Program) -> Bool
    let open: (Service.Program) async -> Bool
    /// Of this Mac, in bytes.
    let memory: Int
    /// A program answers a little after it opened.
    let start: Duration

    public init(memory: Int = Int(ProcessInfo.processInfo.physicalMemory), start: Duration = .seconds(3), isThere: @escaping (Service.Program) -> Bool, open: @escaping (Service.Program) async -> Bool) {
        (self.memory, self.start, self.isThere, self.open) = (memory, start, isThere, open)
    }
}

/// How a program on this Mac stands, while somebody looks at the list.
enum Standing: Equatable {
    case looking
    case models([OnlineCard])
    case empty
    /// It is on this Mac and isn't running.
    case closed
    case opening
    /// Nobody answers, and the app doesn't find it either.
    case missing
    case problem(OnlineProblem)
}

/// Whether a model runs well on this Mac, as far as that can be known before it is tried: from the size of its file, which has to
/// be in memory as a whole, and some room for the text.
enum Fit: Int, Comparable {
    case fine, slow, tooBig

    static func < (one: Fit, other: Fit) -> Bool { one.rawValue < other.rawValue }

    /// Nil for one that runs elsewhere, or whose size nobody says.
    init?(_ card: OnlineCard, memory: Int) {
        guard card.mayBeHere, let bytes = card.bytes else { return nil }
        // About a gigabyte for 8,000 tokens of text, as with a model of 8 billion parts.
        let needed = Double(bytes) + Double(card.holds ?? 8_192) * 125_000, share = needed / Double(memory)
        // The rest is for macOS, this app and whatever else is open.
        self = share <= 0.5 ? .fine : share <= 0.7 ? .slow : .tooBig
    }
}

extension OnlineCard {
    var mayBeHere: Bool { place == .thisMac || place == .thisMacOrAnother }
    /// "5.2 GB"
    private var size: String? { bytes.map { $0.formatted(.byteCount(style: .file)) } }

    /// Behind its name in the menu.
    func short(memory: Int) -> String {
        if !mayBeHere { return "online" }
        let fits = switch Fit(self, memory: memory) { case .slow: "slow on this Mac"; case .tooBig: "too big for this Mac"; case .fine, nil: String?.none }
        return [size, fits].compactMap(\.self).joined(separator: ", ")
    }

    /// Below the menu, for the one that is chosen.
    func long(_ service: Service, memory: Int) -> String {
        let start: String
        switch place {
        case .thisMac: start = "Runs on this Mac."
        case .thisMacOrAnother: start = "Runs on this Mac, unless you linked another computer in \(service.name). You are asked before a book goes there."
        case .online, nil: return "Runs on \(service.name)’s servers and not on this Mac. You are asked before a book is sent."
        }
        // The number stays with its unit at the end of a line.
        let mac = memory.formatted(.byteCount(style: .memory)).replacing(" ", with: "\u{a0}"), size = size?.replacing(" ", with: "\u{a0}")
        switch Fit(self, memory: memory) {
        case .fine: return "\(start) Its \(size ?? "") fit well in the \(mac) of memory."
        case .slow: return "\(start) With \(size ?? "") of \(mac) of memory, the Mac may get slow while it reads."
        case .tooBig: return "Probably too big for this Mac. It needs \(size ?? "") of memory and room for the text, and there are \(mac) for everything.\(place == .thisMac ? "" : " You are asked before a book goes there.")"
        case nil: return "\(start) \(service.name) doesn’t say how big it is."
        }
    }

    /// The largest that fits well comes first, because larger ones read better, and those online come last.
    static func sorted(_ cards: [OnlineCard], memory: Int) -> [OnlineCard] {
        func rank(_ card: OnlineCard) -> Int { card.mayBeHere ? Fit(card, memory: memory)?.rawValue ?? 1 : 3 }
        return cards.enumerated().sorted { one, other in
            let (first, second) = (rank(one.element), rank(other.element))
            if first != second { return first < second }
            // Of those that don't fit well, the smaller one is the better try.
            let (a, b) = (one.element.bytes ?? 0, other.element.bytes ?? 0)
            return a == b ? one.offset < other.offset : first == 0 ? a > b : a < b
        }.map(\.element)
    }
}
