import Foundation

/// Whether the author is writing right now, or has turned to the app. The one place that knows.
///
/// While they write, nothing around the words may appear, move or change (docs/DESIGN.md, "While someone writes"). So
/// whatever would do that asks here first, or waits to hear that they rest or turned to the app.
///
/// It knows nothing of windows. The session says when something was typed. The window says when the pointer moved, when
/// something was clicked or opened, and what has to stay in sight (`WritingWatch` in the app).
@MainActor
public final class WritingAttention {
    public enum State: Hashable, Sendable {
        /// They look at the app: nothing was typed since it was opened, or since they turned to it.
        case onApp
        case writing
        /// The hands have been still for a while. The author may just be thinking, so they haven't turned to the app.
        case resting
    }

    public enum Event: Hashable, Sendable {
        /// The first letter, after looking at the app or after a rest.
        case began
        /// They have been typing steadily for a few seconds. Said once, until they turn to the app.
        case settled
        case rested
        /// Said only if there was writing to turn from.
        case turned
    }

    /// When something may show itself.
    public enum Moment: Hashable, Sendable {
        /// At once, also in the middle of a word.
        case now
        /// Once nobody types.
        case pause
        /// Only while the author looks at the app.
        case onApp
    }

    /// Still for this long is a rest.
    public static let rest: TimeInterval = 5
    /// Typing for this long is steady, with no gap longer than `gap`.
    public static let steady: TimeInterval = 4, gap: TimeInterval = 2
    /// A pointer that moves less than this was only shaken, for example by a hand on the desk.
    public static let reach: CGFloat = 8

    public private(set) var state = State.onApp
    public private(set) var isSettled = false
    /// Something in the app has to stay in sight, so the writing never counts as settled.
    public var needsApp: () -> Bool = { false }

    private let time: () -> TimeInterval
    private let wait: (TimeInterval, @escaping @MainActor () -> Void) -> Void
    private var last: TimeInterval?
    /// When the typing began that goes on now.
    private var start: TimeInterval = 0
    /// One look at the clock is on its way. There is never more than one, and none while nobody types.
    private var isWaiting = false
    /// Where the movement began that goes on now, where the pointer was seen last, and when.
    private var pointer: (from: CGPoint, at: CGPoint, last: TimeInterval)?
    private var observers: [(owner: () -> AnyObject?, tell: (Event) -> Void)] = []

    /// - Parameters:
    ///   - time: seconds that only go up. Tests bring their own.
    ///   - wait: does something after so many seconds.
    public init(
        time: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        wait: @escaping (TimeInterval, @escaping @MainActor () -> Void) -> Void = { seconds, body in
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { MainActor.assumeIsolated { body() } }
        }
    ) {
        self.time = time
        self.wait = wait
    }

    /// Calls back for as long as the owner lives.
    public func observe(_ owner: AnyObject, _ tell: @escaping (Event) -> Void) {
        observers.append(({ [weak owner] in owner }, tell))
    }

    public func allows(_ moment: Moment) -> Bool {
        switch moment {
        case .now: true
        case .pause: state != .writing
        case .onApp: state == .onApp
        }
    }

    // MARK: What happens

    /// Something was typed, dictated or deleted, wherever in the project.
    public func wrote() {
        let now = time()
        if last.map({ now - $0 > Self.gap }) ?? true { start = now }
        last = now
        if !isWaiting { lookAgain(in: Self.rest) }
        if state != .writing {
            state = .writing
            tell(.began)
        }
        if !isSettled, now - start >= Self.steady, !needsApp() {
            isSettled = true
            tell(.settled)
        }
    }

    /// The author does something with the app, or the app has something to say that can't wait.
    public func turned() {
        pointer = nil
        last = nil
        guard state != .onApp || isSettled else { return }
        state = .onApp
        isSettled = false
        tell(.turned)
    }

    /// The pointer lies here while the author writes, so that already its first movement can be told from a shake.
    /// In any coordinates that stay the same.
    public func pointerRests(at point: CGPoint) { pointer = (point, point, time()) }

    public func pointerMoved(to point: CGPoint) {
        guard state != .onApp || isSettled else { return }
        let now = time()
        guard let last = pointer else { return pointerRests(at: point) }
        // After a while it is another movement, from where the last one ended.
        let from = now - last.last < 1 ? last.from : last.at
        pointer = (from, point, now)
        if hypot(point.x - from.x, point.y - from.y) >= Self.reach { turned() }
    }

    private func lookAgain(in seconds: TimeInterval) {
        isWaiting = true
        wait(seconds) { [weak self] in self?.look() }
    }

    private func look() {
        isWaiting = false
        guard state == .writing, let last else { return }
        let still = time() - last
        // A little early is on time.
        if still < Self.rest - 0.01 { return lookAgain(in: Self.rest - still) }
        state = .resting
        tell(.rested)
    }

    private func tell(_ event: Event) {
        observers.removeAll { $0.owner() == nil }
        for observer in observers { observer.tell(event) }
    }
}
