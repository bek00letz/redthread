import Foundation
import WordFiles

/// What a book was made from. Everything on the screen that names it takes the words from here.
public enum BookSource: String, Hashable, Sendable, Codable, CaseIterable {
    case word, pages, fountain

    public init(_ file: URL) {
        self = file.pathExtension.lowercased() == Self.fountainEnding ? .fountain : PagesFile.isOne(file) ? .pages : .word
    }

    public static let fountainEnding = "fountain"

    /// "Word file".
    public var name: String {
        switch self {
        case .word: "Word file"
        case .pages: "Pages document"
        case .fountain: "Fountain file"
        }
    }

    /// Above the sign that a file is being read.
    public var openingTitle: String { "Opening a \(name)" }

    /// When nothing is in the report. Pages makes a copy first, and nobody but Pages can say that nothing was missing in it.
    public var nothingLost: String {
        switch self {
        case .word, .fountain: "Everything in it came across."
        case .pages: "Everything Pages handed over came across."
        }
    }

    /// Below that, in the list itself.
    public var nothingToLookAt: String {
        switch self {
        case .word, .fountain: "There is nothing you need to look at."
        case .pages: "If the document has comments or tracked changes, look for them there."
        }
    }

    /// Below the list of what didn't come across.
    public var reportNote: String {
        switch self {
        case .word, .fountain: "The \(name) itself is unchanged. This list stays with the book, on this Mac."
        case .pages: """
            The Pages document itself is unchanged. Pages doesn’t say whether it left out comments or tracked changes. This list stays with the book, on this Mac.
            """
        }
    }

    /// When the book could not be written to this Mac.
    public func notMade(isDiskFull: Bool) -> String {
        isDiskFull ? "The disk is full. Free some space and open the \(name) again. It is unchanged."
            : "It couldn’t be written to this Mac. The \(name) is unchanged, so you can open it again."
    }
}
