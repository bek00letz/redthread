import AppKit

/// What a key means to somebody who reads.
enum ReadingKey: Equatable {
    case left, right, up, down, next, previous, first, last, open, leave

    init?(_ event: NSEvent) {
        let held = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if held == .command {
            switch event.specialKey {
            case .upArrow, .leftArrow: self = .first
            case .downArrow, .rightArrow: self = .last
            default: return nil
            }
            return
        }
        if event.charactersIgnoringModifiers == " ", held.subtracting(.shift).isEmpty {
            self = held.isEmpty ? .next : .previous
            return
        }
        guard held.isEmpty else { return nil }
        if event.keyCode == 53 {
            self = .leave
            return
        }
        switch event.specialKey {
        case .leftArrow: self = .left
        case .rightArrow: self = .right
        case .upArrow: self = .up
        case .downArrow: self = .down
        case .pageDown: self = .next
        case .pageUp: self = .previous
        case .home: self = .first
        case .end: self = .last
        case .carriageReturn, .enter: self = .open
        default: return nil
        }
    }
}
