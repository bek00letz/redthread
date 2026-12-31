import AppKit

/// Somewhere the author writes something that stays: the page, a title, a note. Not a field that only asks for something,
/// such as the one of a search.
public protocol PlaceToType: NSView {}

extension WritingView: PlaceToType {}
extension PageTitle: PlaceToType {}
extension JottingView: PlaceToType {}
