import AppKit
import OffScreen
import ProjectEditor
import ProjectModel
import ProjectSession
import StoryReading
import Testing
@testable import AskMe
@testable import PeopleBoard
@testable import PinboardPage
@testable import ProjectEditor
@testable import ReadingPages

/// The window of a project as far as it is about what stands in the page's place: the real page, the real board, the real
/// question and the real pages to read, and a list beside them. It is on no screen, and what comes into sight in it fades all the same.
@MainActor
private final class Room {
    final class List: NSView { override var acceptsFirstResponder: Bool { true } }
    enum Place: String, CaseIterable { case page, board, people, question, reading }

    let evening: Evening, host = PageHost(), window: NSWindow, list = List(), desk: KeyboardDesk
    private(set) var pages: PagesController?
    let board: PinboardController, people: PeopleBoardController, reading: ReadingController

    init(_ evening: Evening) {
        self.evening = evening
        board = PinboardController(evening.desk)
        people = PeopleBoardController(PeopleDesk(evening.session, BookReader(evening.session, model: nil)))
        reading = ReadingController(evening.session)
        window = OffScreenSeenWindow(NSSize(width: 900, height: 700))
        let host = host, reading = reading, board = board, people = people, all = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 700)), room = window
        host.view.frame = NSRect(x: 200, y: 0, width: 700, height: 700)
        host.view.autoresizingMask = [.width, .height]
        list.frame = NSRect(x: 0, y: 0, width: 200, height: 700)
        all.addSubview(list)
        all.addSubview(host.view)
        room.contentView = all
        final class Box { weak var pages: PagesController? }
        let box = Box()
        desk = KeyboardDesk(room, writingIn: all) { host.cover?.placeForKeyboard ?? box.pages?.writing.placeToType }
        host.keyboard = { [weak desk] in desk }
        host.onWrite = { box.pages?.writing.focus() }
        host.onCover = { [weak host] in
            if host?.cover !== evening.page { evening.page.closed() }
            if host?.cover !== reading { reading.closed() }
            if host?.cover !== board { board.closed() }
            if host?.cover !== people { people.closed() }
        }
        reading.whereTheyWrote = { box.pages?.writing.place }
        reading.onLeave = { [weak host] in host?.uncover(isToWrite: true) }
        evening.page.onLeave = { [weak host] in host?.uncover(isToWrite: true) }
        people.onLeave = { [weak host] in host?.uncover(isToWrite: true) }
        board.onLeave = { [weak host] in host?.uncover(isToWrite: true) }
        setPages = { box.pages = $0 }
        open()
        window.makeFirstResponder(pages?.writing.placeToType)
    }

    private let setPages: (PagesController?) -> Void

    /// Also when all chapters were gone and are back.
    func open() {
        let session = evening.session
        let new = PagesController(SectionEditor(session: session, section: session.project.outline.all[0], clipboard: Clipboard(type: "test.fragment")))
        pages = new
        setPages(new)
        host.show(new)
    }

    func close() {
        pages = nil
        setPages(nil)
        host.show(nil)
    }

    func cover(_ place: Place) -> (any InPlaceOfPage)? {
        switch place {
        case .page: nil
        case .board: board
        case .people: people
        case .question: evening.page
        case .reading: reading
        }
    }

    func go(to place: Place, isToWrite: Bool = true) { if let other = cover(place) { host.cover(with: other) } else { host.uncover(isToWrite: isToWrite) } }

    func isFading(at place: Place) -> Bool { (cover(place)?.view ?? pages?.view)?.layer?.animation(forKey: "fade") != nil }

    /// What is wrong, if this is where the author is. Empty if they see exactly that, all of it, and nothing else.
    func problems(at place: Place, isInList: Bool = false) -> [String] {
        var found: [String] = []
        func check(_ isRight: Bool, _ what: String) { if !isRight { found.append(what) } }
        let seen = host.view.subviews.filter { !$0.isHidden }, right = cover(place)?.view ?? pages?.view
        guard let shown = right ?? seen.first else { return ["nothing is there"] }
        check(seen.count == 1 && seen.first === shown, "\(seen.count) are shown, and \(seen.contains(shown) ? "one of them is" : "none is") the right one")
        check(shown.window === window && !shown.isHiddenOrHasHiddenAncestor, "it is out of sight")
        check(shown.alphaValue == 1, "it is drawn at \(shown.alphaValue)")
        if right != nil { check(shown.frame == host.view.bounds, "it fills \(shown.frame) of \(host.view.bounds)") }
        let fades = (shown.layer?.animationKeys() ?? []).compactMap { shown.layer?.animation(forKey: $0) as? CABasicAnimation }.filter { $0.keyPath == "opacity" }
        check(fades.allSatisfy { ($0.toValue as? NSNumber)?.doubleValue == 1 && $0.isRemovedOnCompletion }, "a fade ends elsewhere")
        check((evening.desk.sight() != nil) == (place == .board), "the board is \(place == .board ? "asleep" : "awake")")
        check((place == .reading) == reading.isShown, "the pages are \(place == .reading ? "asleep" : "awake")")
        if place == .reading {
            let parts = [reading.open, reading.whole] as [NSView]
            check(parts.filter { !$0.isHidden }.count == 1 && parts.allSatisfy { $0.alphaValue == 1 }, "the pages and the whole book are both there, or neither")
        } else { check(reading.open.book == nil && !reading.typesetting.isBusy, "the pages still take room") }
        let there = ([pages, cover(place)] as [NSViewController?]).compactMap { $0 }
        check(host.children.count == there.count && there.allSatisfy { one in host.children.contains { $0 === one } }, "somebody is left behind")
        let holder = desk.holder
        if isInList { check(holder === list, "the list lost the keyboard to \(name(holder))") } else if right != nil {
            check(holder?.isDescendant(of: shown) == true && holder?.isHiddenOrHasHiddenAncestor == false, "the keyboard is in \(name(holder))")
        }
        return found
    }

    private func name(_ view: NSView?) -> String { view.map { "\(type(of: $0))" } ?? "nobody" }
}

@Suite("What stands in the page's place", .serialized) @MainActor
struct PageHostTests {
    /// Every way from one to another, after every other one.
    @Test("From any to any, on every way of four steps", arguments: [false, true])
    func ways(isReduced: Bool) throws {
        let before = Motion.asksTheMac
        defer { Motion.asksTheMac = before }
        Motion.asksTheMac = { isReduced }
        var wrong: Set<String> = []
        for first in Room.Place.allCases { for second in Room.Place.allCases { for third in Room.Place.allCases { for fourth in Room.Place.allCases {
            let room = Room(try Evening(holes: AskMeTests.holes)), way = [first, second, third, fourth]
            for (step, place) in way.enumerated() {
                let isNew = place != (step == 0 ? .page : way[step - 1])
                room.go(to: place)
                var found = room.problems(at: place)
                if isNew, room.isFading(at: place) == isReduced { found.append(isReduced ? "it fades" : "it doesn't fade") }
                for problem in found { wrong.insert("\(way.prefix(step + 1).map(\.rawValue).joined(separator: ", ")): \(problem)") }
            }
        } } } }
        let shortest = wrong.sorted { ($0.count, $0) < ($1.count, $1) }
        #expect(shortest.isEmpty, "\(shortest.count): \(shortest.prefix(8).joined(separator: "\n"))")
    }

    /// A chapter that is longer than the window, so that the page can be scrolled.
    private static let long = AskMeTests.holes + (1...60).map { (0, "She counted \($0) lamps along the wall before the rain put them out, and then she counted them again.") }

    @Test("At random between all of them, at any moment of a fade", arguments: 1...12)
    func atRandom(seed: UInt64) async throws {
        var dice = Dice(seed), isReduced = false, place = Room.Place.page, isInList = false, steps: [String] = []
        let before = Motion.asksTheMac, room = Room(try Evening(holes: Self.long))
        // Where the author left the page, and the pages they turned to, for as long as nothing gives either another size.
        var left = room.pages?.writing.place, read: [Int]?
        defer { Motion.asksTheMac = before }
        for _ in 0..<60 {
            Motion.asksTheMac = { isReduced }
            let to = Room.Place.allCases.randomElement(using: &dice)!
            switch Int.random(in: 0..<16, using: &dice) {
            case 0:
                isReduced.toggle()
                steps.append("Reduce Motion \(isReduced)")
                continue
            case 1:
                steps.append("the chapters go and come back")
                room.close()
                room.open()
                left = nil
                if place == .page {
                    room.pages?.writing.focus()
                    isInList = false
                }
            case 2:
                let size = NSSize(width: Int.random(in: 500...1400, using: &dice), height: Int.random(in: 400...900, using: &dice))
                steps.append("the window is \(Int(size.width)) by \(Int(size.height))")
                room.window.setContentSize(size)
                (left, read) = (nil, nil)
            case 3:
                steps.append("the keyboard goes to the list, and then the page is needed")
                room.window.makeFirstResponder(room.list)
                room.go(to: .page, isToWrite: false)
                (place, isInList) = (.page, true)
            case 4:
                steps.append("the keyboard goes to the list")
                room.window.makeFirstResponder(room.list)
                isInList = true
            case 5, 6:
                guard place == .page, let clip = room.pages?.writing.page.enclosingScrollView?.contentView else { continue }
                steps.append("the page is scrolled")
                clip.scroll(to: clip.constrainBoundsRect(clip.bounds.offsetBy(dx: 0, dy: CGFloat(Int.random(in: -900...900, using: &dice)))).origin)
                clip.enclosingScrollView?.reflectScrolledClipView(clip)
                left = room.pages?.writing.place
            case 7, 8:
                guard place == .reading, let book = room.reading.open.book else { continue }
                if Bool.random(using: &dice) {
                    steps.append("another page")
                    room.reading.open.go(to: Int.random(in: 0..<book.pages.count, using: &dice))
                    read = room.reading.open.pages
                } else {
                    steps.append("the whole book, or out of it")
                    room.reading.strip.place.onPress()
                    isInList = false
                }
            case 9:
                steps.append("the window is out of sight for a moment")
                room.host.view.isHidden = true
                room.host.view.isHidden = false
                if !isInList { room.desk.neverNobodys() }
            default:
                steps.append(to.rawValue)
                if to != place { read = nil }
                room.go(to: to)
                // Pages that are there already come with everything else.
                if to == .reading, place != .reading { #expect(!room.reading.open.isAppearing, "A fade within a fade") }
                // On the page already, nobody moves the keyboard.
                if to != .page || place != .page { isInList = false }
                place = to
            }
            // As after every click and key in a window.
            room.window.layoutIfNeeded()
            var problems = room.problems(at: place, isInList: isInList)
            if place == .page {
                let now = room.pages?.writing.place
                if let left, now != left { problems.append("the page is scrolled from \(left) to \(String(describing: now))") }
                left = now
            } else if place == .reading, let read, room.reading.open.book != nil, room.reading.open.pages != read { problems.append("they read \(read) and see \(room.reading.open.pages)") }
            #expect(problems == [], "After \(steps.suffix(6).joined(separator: ", "))")
            if !problems.isEmpty { return }
            if Int.random(in: 0..<3, using: &dice) == 0 { try await Task.sleep(for: .milliseconds(Int.random(in: 1...300, using: &dice))) }
            let later = room.problems(at: place, isInList: isInList)
            #expect(later == [], "A moment after \(steps.suffix(6).joined(separator: ", "))")
            if !later.isEmpty { return }
        }
    }
}
