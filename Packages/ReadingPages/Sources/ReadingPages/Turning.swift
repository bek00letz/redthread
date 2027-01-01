import Foundation

/// Where the reader is between the openings of a book, and how that moves: with the fingers while they are down, and then
/// on a spring that can be caught at any moment. It counts in openings and knows nothing of views.
struct Turning: Equatable {
    /// 3.5 is halfway between the fourth and the fifth.
    private(set) var position = 0.0
    private(set) var target = 0
    var last = 0 { didSet { if target > last { jump(to: last) } } }
    private var velocity = 0.0
    /// While fingers are down: where it was when they came, and how far they have gone.
    private var pull: (start: Int, from: Double, way: Double)?

    /// How long it takes, as the eye sees it.
    private static let time = 0.34
    private static let stiffness = 2 * Double.pi / time

    static func == (a: Turning, b: Turning) -> Bool { a.position == b.position && a.target == b.target && a.isHeld == b.isHeld }

    var isHeld: Bool { pull != nil }
    var isAtRest: Bool { pull == nil && velocity == 0 && position == Double(target) }

    /// - Returns: false if there is nothing further that way.
    @discardableResult
    mutating func turn(by change: Int) -> Bool {
        let next = target + change
        guard (0...last).contains(next) else {
            // It gives a little and comes back, so the reader feels that the book ends here.
            if isAtRest { velocity = change > 0 ? 1.6 : -1.6 }
            return false
        }
        pull = nil
        target = next
        return true
    }

    mutating func jump(to opening: Int) {
        target = min(max(opening, 0), last)
        (position, velocity, pull) = (Double(target), 0, nil)
    }

    // MARK: Fingers

    /// Fingers are down. Whatever was moving stops under them.
    mutating func hold() {
        guard pull == nil else { return }
        pull = (Int(position.rounded()), position, 0)
        velocity = 0
    }

    mutating func drag(by way: Double) {
        hold()
        pull?.way += way
        guard let pull else { return }
        let wanted = pull.from + pull.way
        // Past either end it follows more and more slowly.
        func slowed(_ over: Double) -> Double { 0.3 * over / (1 + over) }
        position = wanted < 0 ? -slowed(-wanted) : wanted > Double(last) ? Double(last) + slowed(wanted - Double(last)) : wanted
    }

    /// - Parameter speed: of the fingers, in openings a second. However fast, it is one opening at a time.
    mutating func letGo(speed: Double) {
        guard let pull else { return }
        self.pull = nil
        let aim = (position + speed * 0.15).rounded()
        target = Int(min(max(aim, Double(pull.start - 1), 0), Double(pull.start + 1), Double(last)))
        velocity = min(max(speed, -8), 8)
    }

    // MARK: The spring

    mutating func advance(by step: TimeInterval) {
        guard pull == nil, !isAtRest else { return }
        // A spring that arrives without swinging, worked out exactly, so that it doesn't matter how often a screen is drawn.
        let away = position - Double(target), slope = velocity + Self.stiffness * away, fading = exp(-Self.stiffness * step)
        let now = (away + slope * step) * fading
        velocity = (velocity - Self.stiffness * slope * step) * fading
        position = Double(target) + now
        if abs(now) < 0.0004, abs(velocity) < 0.02 { (position, velocity) = (Double(target), 0) }
    }

    /// For whoever wants no motion.
    mutating func arrive() { if pull == nil { jump(to: target) } }
}
