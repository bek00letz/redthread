import AppKit
import PrintedPages

/// A page for VoiceOver: all of its text, with its number.
final class SpokenPage: NSAccessibilityElement {
    private struct Place: @unchecked Sendable {
        weak var view: OpenBookView?
        let page: Int
    }

    private let place: Place

    @MainActor
    init(_ words: String, _ name: String, at page: Int, in view: OpenBookView) {
        place = Place(view: view, page: page)
        super.init()
        setAccessibilityParent(view)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel(name)
        setAccessibilityValue(words.isEmpty ? "Empty" : words)
        setAccessibilityIdentifier("ReadingPage")
        func action(_ name: String, _ work: @escaping @MainActor (OpenBookView) -> Void) -> NSAccessibilityCustomAction {
            NSAccessibilityCustomAction(name: name) { [place] in
                MainActor.assumeIsolated {
                    guard let view = place.view else { return false }
                    work(view)
                    return true
                }
            }
        }
        setAccessibilityCustomActions([
            action("Next page") { $0.turn(by: 1) }, action("Previous page") { $0.turn(by: -1) },
            action("Write here") { $0.onWrite(page) },
        ])
    }

    /// AppKit asks on the main thread, though its headers don't say so.
    override func accessibilityFrame() -> NSRect {
        let place = place
        return MainActor.assumeIsolated { place.view.map { NSAccessibility.screenRect(fromView: $0, rect: $0.frame(of: place.page)) } ?? .zero }
    }
}

/// What pages are called, in the strip and for VoiceOver.
enum PageWords {
    /// The number a reader would count. A page of a book has one also where none is printed, such as on a dedication.
    static func number(of page: Int, in book: PrintedPages) -> Int? { book.design.isBound ? page + 1 : book.pages[page].number }

    static func name(of page: Int, in book: PrintedPages) -> String { number(of: page, in: book).map { "Page \($0)" } ?? "Title page" }

    static func count(of book: PrintedPages) -> String { book.pages.count == 1 ? "1 page" : "\(book.pages.count) pages" }

    /// - Parameter isShort: for a narrow window.
    static func place(of pages: [Int], in book: PrintedPages, isShort: Bool) -> String {
        let last = book.pages.indices.last.flatMap { number(of: $0, in: book) } ?? book.pages.count
        let numbers = pages.compactMap { number(of: $0, in: book) }
        guard let first = numbers.first else { return "Title page" }
        let isOne = numbers.count == 1
        if isShort { return "\(isOne ? "\(first)" : "\(first)–\(numbers[numbers.count - 1])") of \(last)" }
        return "\(isOne ? "Page \(first)" : "Pages \(first) and \(numbers[numbers.count - 1])") of \(last)"
    }
}
