import AppKit
import OffScreen
import SwiftUI
import Testing
@testable import ModelPages

/// A page in a window that is on no screen.
@MainActor final class Shown {
    let window: NSWindow, host: NSHostingView<AnyView>

    init(_ page: some View, width: CGFloat? = nil, _ appearance: NSAppearance.Name = .aqua, scale: CGFloat = 1) {
        // SwiftUI makes what VoiceOver reads only once somebody asks for it. This tells only the program the tests run in.
        NSApplication.shared.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))
        host = NSHostingView(rootView: AnyView(page.frame(width: width).environment(\.wordScale, scale)))
        window = OffScreenSeenWindow(NSSize(width: 100, height: 100))
        window.appearance = NSAppearance(named: appearance)
        window.contentView = host
        settle()
    }

    func settle() {
        host.layoutSubtreeIfNeeded()
        window.setContentSize(host.fittingSize)
        host.layoutSubtreeIfNeeded()
    }

    struct Element {
        let object: NSObject
        /// SwiftUI's own elements answer everything VoiceOver asks and don't say which protocol that is.
        private func ask(_ name: String) -> Any? { object.responds(to: Selector(name)) ? object.perform(Selector(name))?.takeUnretainedValue() : nil }
        var role: NSAccessibility.Role? { (ask("accessibilityRole") as? String).map(NSAccessibility.Role.init) }
        var words: String { ["accessibilityLabel", "accessibilityTitle", "accessibilityValue"].lazy.compactMap { ask($0) as? String }.first { !$0.isEmpty } ?? "" }
        var children: [Element] { (ask("accessibilityChildren") as? [NSObject] ?? []).map(Element.init) }
        /// On the screen, if there were one.
        var frame: NSRect { object.responds(to: Selector(("accessibilityFrame"))) ? object.value(forKey: "accessibilityFrame") as? NSRect ?? .zero : .zero }
        func press() { _ = object.perform(Selector(("accessibilityPerformPress"))) }
    }

    /// Everything VoiceOver finds.
    var spoken: [Element] {
        func all(_ element: Element) -> [Element] { [element] + element.children.flatMap(all) }
        return all(Element(object: host))
    }

    func says(_ words: String) -> Bool { spoken.contains { $0.words.contains(words) } }

    func press(_ words: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        settle()
        let button = try #require(spoken.first { $0.words == words && $0.role == .button }, "\(spoken.map(\.words))", sourceLocation: sourceLocation)
        button.press()
    }

    func draw(_ name: String, in folder: String) throws {
        settle()
        let size = host.bounds.size, scale = 2.0
        let picture = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale), bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        picture.size = size
        host.cacheDisplay(in: host.bounds, to: picture)
        try picture.representation(using: .png, properties: [:])?.write(to: URL(filePath: folder).appending(path: "\(name).png"))
    }
}
