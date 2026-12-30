import Foundation

/// Why a file could not be brought in, in words the app can show as they are.
public enum WordFileError: Error, Hashable, Sendable {
    /// What a file turned out to be when it was not a Word document.
    public enum OtherFormat: Hashable, Sendable {
        case olderWord, richText, pdf, openDocument, pages, spreadsheetOrSlides, webPage, unknown
    }

    case unreadable
    case empty
    case notWord(OtherFormat)
    case passwordProtected
    /// The end of the file is missing, as after a download that stopped.
    case cutOff
    case damaged
    /// Far larger or more tangled than a book can be. Usually made to cause trouble.
    case tooLarge

    /// One sentence saying what is wrong.
    public var message: String {
        switch self {
        case .unreadable: "This file could not be read."
        case .empty: "This file is empty."
        case .notWord(.olderWord): "This file uses the older Word format from before 2007."
        case .notWord(.richText): "This is a rich text file, not a Word document."
        case .notWord(.pdf): "This is a PDF, not a Word document."
        case .notWord(.openDocument): "This is an OpenDocument file, not a Word document."
        case .notWord(.pages): "This is a Pages document, not a Word document."
        case .notWord(.spreadsheetOrSlides): "This is a spreadsheet or a presentation, not a Word document."
        case .notWord(.webPage): "This is a web page, not a Word document."
        case .notWord(.unknown): "This is not a Word document."
        case .passwordProtected: "This document is protected with a password."
        case .cutOff: "The end of this document is missing."
        case .damaged: "This document is damaged."
        case .tooLarge: "This document is too large to open."
        }
    }

    /// One sentence saying what to do next.
    public var suggestion: String {
        switch self {
        case .unreadable: "Check that it is still there and that you may open it, then try again."
        case .empty: "Look for another copy of it."
        case .notWord(.olderWord), .notWord(.richText), .notWord(.openDocument), .notWord(.webPage):
            "Open it in Word, Pages or another word processor, save it as a Word document (.docx), and try again."
        case .notWord(.pages): "Open it in Pages, choose File, Export To, Word, and try again."
        case .notWord(.pdf): "Look for the document it was made from."
        case .notWord: "Choose a file whose name ends in .docx."
        case .passwordProtected: "Open it in Word, remove the password, save a copy, and bring in the copy."
        case .cutOff: "Download or copy it again. If that does not help, look for an older copy."
        case .damaged: "Open it in Word, which can sometimes repair it, save a copy, and bring in the copy."
        case .tooLarge: "Open it in Word, split it into smaller documents, and bring them in one at a time."
        }
    }
}

extension WordFileError: LocalizedError {
    public var errorDescription: String? { message }
    public var recoverySuggestion: String? { suggestion }
}

/// The most that is ever read, so no file can fill the memory or keep the Mac busy without end.
/// Far above any real book: 120,000 words need about 2 MB of text inside the file.
struct ReadingLimits: Sendable {
    var fileBytes = 1 << 30
    var textPartBytes = 160 << 20
    var pictureBytes = 256 << 20
    var allBytes = 2 << 30
    var elements = 12_000_000
    var depth = 200
    var parts = 60_000

    static let standard = ReadingLimits()
}
