import AppKit

/// Somewhere the author writes something that stays: the page, a title, a note. Not a field that only asks for something,
/// such as the one of a search.
public protocol PlaceToType: NSView {}

extension WritingView: PlaceToType {}
extension PageTitle: PlaceToType {}
extension JottingView: PlaceToType {}

/// A page or a panel that knows which of its views the keyboard belongs in.
@MainActor
public protocol KeyboardKeeper: NSViewController {
    func focus()
}

/// Something that stands in the page's place for a while. It has the keyboard as soon as it is there.
public protocol InPlaceOfPage: KeyboardKeeper {
    /// Where the keyboard goes when nobody has it.
    var placeForKeyboard: NSView? { get }
}
