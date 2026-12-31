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
