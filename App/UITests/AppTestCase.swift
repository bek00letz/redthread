import AppKit
import XCTest

/// Starts the real, sandboxed app with invented text, and helps to look at it.
@MainActor
class AppTestCase: XCTestCase {
    var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
    }

    override func tearDown() async throws { app?.terminate() }

    /// - Parameter showsWindow: false if the app begins with a question instead.
    func launch(_ folder: String, fresh: Bool = true, showsWindow: Bool = true, _ more: [String: String] = [:]) {
        app = XCUIApplication()
        // The bars most people see. The machine these checks run on has no trackpad, and shows them all the time.
        var values = ["RehearsalFolder": folder, "RehearsalSize": "1080x760", "AppleShowScrollBars": "WhenScrolling"]
        if fresh { values["RehearsalStart"] = "fresh" }
        values.merge(more) { $1 }
        app.launchArguments = values.sorted { $0.key < $1.key }.flatMap { ["-\($0.key)", $0.value] }
        app.launch()
        if showsWindow { XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 20)) }
    }

    var page: XCUIElement { app.windows.firstMatch.textViews.firstMatch }
    var text: String { page.value as? String ?? "" }

    func choose(_ menu: String, _ item: String) {
        app.menuBars.menuBarItems[menu].click()
        app.menuBars.menuItems[item].firstMatch.click()
    }

    /// Chooses from the menu behind an item of the menu bar.
    func choose(_ menu: String, _ item: String, _ inside: String) {
        app.menuBars.menuBarItems[menu].click()
        app.menuBars.menuItems[item].firstMatch.hover()
        choose(inOpenMenu: inside)
    }

    /// Chooses from the menu that is open, whatever opened it. The menu bar has items of the same name. While it is closed
    /// they have no size, and `firstMatch` would take one of them.
    func choose(inOpenMenu title: String, line: UInt = #line) { choose(inOpenMenu: NSPredicate(format: "title == %@", title), title, line: line) }

    func choose(inOpenMenu which: NSPredicate, _ what: String, line: UInt = #line) {
        let items = app.menuItems.matching(which)
        func item() -> XCUIElement? { items.allElementsBoundByIndex.first { $0.frame.width > 0 && $0.isHittable } }
        wait("\(what) is in the menu", { item() != nil }, line: line)
        item()?.click()
    }

    /// Chooses from the menu of a row, or of anything else that has one.
    func choose(_ title: String, fromMenuOf element: XCUIElement, line: UInt = #line) {
        element.rightClick()
        choose(inOpenMenu: title, line: line)
    }

    func keep(_ name: String) {
        // Nothing under the pointer shows its tip or its highlight.
        pointElsewhere()
        // Animations have ended and the caret is where it stays.
        Thread.sleep(forTimeInterval: 0.8)
        let picture = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    /// Moves the pointer off the sidebar and off everything that would react to it.
    func pointElsewhere() {
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.02)).hover()
    }

    func wait(_ what: String, _ isTrue: () -> Bool, line: UInt = #line) {
        let end = Date().addingTimeInterval(8)
        while !isTrue(), Date() < end { Thread.sleep(forTimeInterval: 0.2) }
        XCTAssertTrue(isTrue(), what, line: line)
    }

    /// The whole screen, because an open menu is a window of its own.
    func keepScreen(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    /// Measures words against what is behind them, as they are on the screen. AppKit has colours of its
    /// own for a chosen row, and only the screen shows who won.
    func assertReadable(_ element: XCUIElement, _ what: String, line: UInt = #line) {
        // Drawn into a picture whose colours are sRGB. The colours a bitmap hands out are in a space of its own.
        guard let picture = element.screenshot().image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let space = CGColorSpace(name: CGColorSpace.sRGB), let canvas = CGContext(
                  data: nil, width: picture.width, height: picture.height, bitsPerComponent: 8, bytesPerRow: picture.width * 4,
                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ), let data = canvas.data
        else { return XCTFail("There is no picture of \(what)", line: line) }
        canvas.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        let parts = data.assumingMemoryBound(to: UInt8.self)
        var counts: [[Int]: Int] = [:]
        for start in stride(from: 0, to: picture.width * picture.height * 4, by: 4) {
            counts[(0..<3).map { Int(parts[start + $0]) }, default: 0] += 1
        }
        func luminance(_ parts: [Int]) -> Double {
            let light = parts.map { Double($0) / 255 }.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            return 0.2126 * light[0] + 0.7152 * light[1] + 0.0722 * light[2]
        }
        // Most of it is the background. The insides of the letters are the colour furthest from it.
        let behind = luminance(counts.max { $0.value < $1.value }?.key ?? [0, 0, 0])
        let best = counts.keys.map(luminance).map { (max($0, behind) + 0.05) / (min($0, behind) + 0.05) }.max() ?? 0
        XCTAssertGreaterThanOrEqual(best, 4.5, "\(what) can't be read", line: line)
    }

    /// For a check that fails: the windows, and what a sheet on them says.
    var whatIsThere: String {
        let windows = app.windows.allElementsBoundByIndex.map(\.title)
        let sheets = app.sheets.staticTexts.allElementsBoundByIndex.prefix(6).map { $0.value as? String ?? "" }
        return "There are windows \(windows) and sheets \(sheets)"
    }

    func assertComes(_ element: XCUIElement, _ what: String, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 10), "\(what) didn't come. \(whatIsThere)", line: line)
    }

    func assertGoes(_ element: XCUIElement, _ what: String, line: UInt = #line) {
        XCTAssertTrue(element.waitForNonExistence(timeout: 10), "\(what) didn't go. \(whatIsThere)", line: line)
    }
}
