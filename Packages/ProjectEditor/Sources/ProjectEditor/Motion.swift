import AppKit

/// How things move in the app: they start fast and settle without overshooting, like a spring that is fully damped.
@MainActor
public enum Motion {
    public static var isReduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// How long a page takes to slide to its place, as the eye sees it.
    static let slide: TimeInterval = 0.35

    public static func settle(_ context: NSAnimationContext, _ duration: TimeInterval = 0.32) {
        context.duration = duration
        context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
    }
}
