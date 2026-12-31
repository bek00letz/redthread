import Foundation
import ProjectSession

/// Why a Pages document did not become a book, with what to do next.
public enum PagesFailure: Error, Hashable, Sendable {
    case notInstalled
    /// macOS could not start it.
    case notStarted
    /// The author said no when macOS asked, now or earlier.
    case notAllowed
    case locked
    case inCloud
    case diskFull
    /// The document itself is gone or may not be read.
    case unreadable
    /// Pages said that it can't open the document.
    case notOpened
    /// Pages opened it, and no Word copy came of it.
    case notExported
    /// The copy is there, and isn't a Word file that can be read.
    case badCopy
    case tooLarge
    case noAnswer
    /// Pages was quit, by the author or by itself, before it was done.
    case closed

    /// A way out that the app itself can take the author to.
    public enum Way: Hashable, Sendable {
        case automationSettings, showPages

        public var title: String {
            switch self {
            case .automationSettings: "Open System Settings"
            case .showPages: "Show Pages"
            }
        }
    }

    public var way: Way? {
        switch self {
        case .notAllowed: .automationSettings
        case .noAnswer: .showPages
        default: nil
        }
    }

    private static let byHand = "Or open it in Pages, choose File, Export To, Word, and open the new file here."

    private func advice(_ app: String) -> String {
        switch self {
        case .notInstalled: """
            Only Pages can read this document, and it isn’t on this Mac. Get Pages from the App Store, then open the document again. \
            Or export it as a Word file on a device that has Pages, and open that one here.
            """
        case .notStarted: "Pages couldn’t be started. Open it yourself to see why, then open the document again."
        case .notAllowed: """
            \(app) isn’t allowed to ask Pages for it. In System Settings, choose Privacy & Security, then Automation, and turn on \
            Pages under \(app). Then open the document again. \(Self.byHand)
            """
        case .locked: "It is protected with a password. In Pages, make a copy of it, remove the password from the copy, and open the copy here."
        case .inCloud: "It is still in iCloud and couldn’t be downloaded. Check that this Mac is online, then open it again."
        case .diskFull: "There isn’t enough room on this Mac for a copy of it. Free some space, then open it again."
        case .unreadable: "This document could not be read. Check that it is still there and that you may open it, then try again."
        case .notOpened: """
            Pages couldn’t open it. Open it in Pages yourself to see why. If it was made with a newer version, look for an update \
            of Pages in the App Store.
            """
        case .notExported: "Pages couldn’t make a Word copy of it. Open the document again to try once more. \(Self.byHand)"
        case .badCopy: "The Word copy that Pages made can’t be read. Open the document in Pages to see whether it is damaged there."
        case .tooLarge: "It is far larger than a book. In Pages, divide it into smaller documents, and open them one at a time."
        case .noAnswer: "Pages didn’t answer. It may be showing a question of its own. Answer that first, then open the document again. \(Self.byHand)"
        case .closed: "Pages was closed before it was done. Open the document again."
        }
    }

    /// - Parameters:
    ///   - name: that of the document.
    ///   - app: what this app is called.
    public func words(for name: String, app: String) -> Explanation {
        Explanation("\(Quoted.name(name)) can’t be opened", advice(app))
    }

    /// Whatever went wrong on the way. What nobody foresaw means that the document couldn't be read.
    public init(_ error: any Error) {
        self = switch error {
        case let known as PagesFailure: known
        case let file as CocoaError where file.code == .fileWriteOutOfSpace: .diskFull
        case let file as CocoaError where file.isUbiquitousFileError: .inCloud
        default: .unreadable
        }
    }
}
