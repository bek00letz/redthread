import AppKit

/// How things move in the app: they start fast and settle without overshooting, like a spring that is fully damped.
@MainActor
public enum Motion {
    public static var isReduced: Bool { asksTheMac() }
    /// Tests answer it themselves.
    static var asksTheMac: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// How long a page takes to slide to its place, as the eye sees it.
    static let slide: TimeInterval = 0.35

    public static func settle(_ context: NSAnimationContext, _ duration: TimeInterval = 0.32) {
        context.duration = duration
        context.timingFunction = settling
    }

    static let settling = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)

    /// Only how strongly a view is drawn, from where it is at this moment, so it can turn around on the way.
    /// - Parameter duration: how long it takes, as the eye sees it. With Reduce Motion it is a short plain cross-fade.
    public static func fade(_ view: NSView, to alpha: CGFloat, _ duration: TimeInterval = 0.2) {
        let now = view.layer?.presentation()?.opacity ?? Float(view.alphaValue)
        view.alphaValue = alpha
        guard let layer = view.layer, view.window?.isVisible == true, now != Float(alpha) else { return }
        let fade: CABasicAnimation
        if isReduced {
            fade = CABasicAnimation(keyPath: "opacity")
            fade.duration = min(duration, 0.2)
        } else {
            let spring = CASpringAnimation(perceptualDuration: duration, bounce: 0)
            spring.keyPath = "opacity"
            spring.duration = spring.settlingDuration
            fade = spring
        }
        fade.fromValue = now
        fade.toValue = Float(alpha)
        layer.add(fade, forKey: "fade")
    }
}

extension NSView {
    /// For what takes the place of something else. Only the drawing starts from nothing: the view itself is there from the first
    /// moment, so whoever asks how strongly it is drawn, or takes it away on the way, finds it as it is meant to be.
    public func fadeIn(_ duration: TimeInterval = 0.25) {
        alphaValue = 1
        layer?.removeAnimation(forKey: "fade")
        guard window?.isVisible == true, !Motion.isReduced else { return }
        wantsLayer = true
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = duration
        fade.timingFunction = Motion.settling
        layer?.add(fade, forKey: "fade")
    }
}
