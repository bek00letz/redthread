import Foundation

/// Text the author wrote, compared scalar by scalar.
///
/// Swift's own `String` calls "é" typed as one character and "é" typed as "e" plus an accent equal.
/// That is right for searching and wrong for proving nothing changed, so author text uses this instead.
public struct ExactString: Hashable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
    public let string: String

    public init(_ string: String) {
        var native = string
        native.makeContiguousUTF8()
        self.string = native
    }

    public init(stringLiteral value: String) {
        self.init(value)
    }

    public static func == (left: ExactString, right: ExactString) -> Bool {
        left.string.utf8.elementsEqual(right.string.utf8)
    }

    public func hash(into hasher: inout Hasher) {
        for byte in string.utf8 { hasher.combine(byte) }
        hasher.combine(0xFF as UInt8)
    }

    public var isEmpty: Bool { string.isEmpty }

    /// Length in UTF-16 units, which is how AppKit counts.
    public var length: Int { string.utf16.count }

    public var description: String { string }

    /// Order by bytes, so a file is written the same way on every Mac and in every language.
    package func precedes(_ other: ExactString) -> Bool {
        string.utf8.lexicographicallyPrecedes(other.string.utf8)
    }
}

/// A name from a list that stays open, such as a kind of text or a form.
/// A name this version does not know is kept and written back unchanged.
public protocol OpenName: Hashable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
    var name: ExactString { get }
    init(name: ExactString)
}

extension OpenName {
    public init(stringLiteral value: String) {
        self.init(name: ExactString(value))
    }

    public var description: String { name.string }
}
