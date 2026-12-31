import AppKit
import Testing
@testable import ProjectEditor

/// What is around the page fades and comes back, and nothing about it changes otherwise.
@Suite("Everything but the page") @MainActor
struct SurroundingsTests {
    private let root = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
    private let sidebar = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 400))
    private let middle = NSView(frame: NSRect(x: 200, y: 0, width: 400, height: 400))
    private let strip = NSView(frame: NSRect(x: 0, y: 370, width: 400, height: 30))
    private let page = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 370))
    private let button = NSButton(frame: NSRect(x: 10, y: 10, width: 80, height: 24))
    private let surroundings = Surroundings()

    init() {
        root.addSubview(sidebar)
        root.addSubview(middle)
        middle.addSubview(page)
        middle.addSubview(strip)
        sidebar.addSubview(button)
        strip.alphaValue = 0.5
    }

    private func fade() { surroundings.fade(around: [page], in: [root], on: root) }

    @Test("Only what has no page in it is taken, whole")
    func whatIsAround() {
        #expect(Surroundings.around([page], in: [root]) == [sidebar, strip])
        strip.isHidden = true
        #expect(Surroundings.around([page], in: [root]) == [sidebar])
        // Two pages, and one of them on its own.
        #expect(Surroundings.around([page, sidebar], in: [root]) == [])
    }

    @Test("It fades and comes back as it was, in the same place, and can be clicked all the while")
    func thereAndBack() {
        let views = [root, sidebar, middle, strip, page, button], frames = views.map(\.frame)
        fade()
        #expect(surroundings.isFaded)
        #expect(sidebar.alphaValue == 0 && strip.alphaValue == 0 && page.alphaValue == 1 && middle.alphaValue == 1)
        #expect(views.map(\.frame) == frames)
        #expect(root.hitTest(NSPoint(x: 20, y: 20)) === button)
        // Once more changes nothing, and what is remembered is still from before.
        fade()
        surroundings.comeBack()
        #expect(!surroundings.isFaded)
        #expect(sidebar.alphaValue == 1 && strip.alphaValue == 0.5)
        #expect(views.map(\.frame) == frames)
        // And at once the other way.
        fade()
        surroundings.comeBack()
        #expect(sidebar.alphaValue == 1 && strip.alphaValue == 0.5)
    }

    @Test("What somebody else has shown in the meantime is left to them")
    func shownByOthers() {
        fade()
        strip.alphaValue = 1
        surroundings.comeBack()
        #expect(strip.alphaValue == 1 && sidebar.alphaValue == 1)
    }

    @Test("Without a page nothing fades")
    func noPage() {
        surroundings.fade(around: [], in: [root], on: root)
        #expect(!surroundings.isFaded && sidebar.alphaValue == 1)
    }
}
