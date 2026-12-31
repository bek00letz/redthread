import Foundation

/// Why a file could not be brought in, in words the app can show as they are.
public enum WordFileError: Error, Hashable, Sendable {
    /// What a file turned out to be when it was not a Word document.
    public enum OtherFormat: Hashable, Sendable, CaseIterable {
        case olderWord, richText, pdf, openDocument, pages, googleDocs, scrivener, spreadsheetOrSlides, webPage, unknown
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
    /// Something else than plain text, whatever its name says.
    case notFountain

    /// One sentence saying what is wrong.
    public var message: String {
        switch self {
        case .unreadable: "This file could not be read."
        case .empty: "This file is empty."
        case .notWord(.olderWord): "This file uses the older Word format from before 2007."
        case .notWord(.richText): "This is a rich text file, not a Word file."
        case .notWord(.pdf): "This is a PDF, not a Word file."
        case .notWord(.openDocument): "This is an OpenDocument file, not a Word file."
        case .notWord(.pages): "This is a Pages document, not a Word file."
        case .notWord(.googleDocs): "This is only a link to a document in Google Docs."
        case .notWord(.scrivener): "This is a Scrivener project, not a Word file."
        case .notWord(.spreadsheetOrSlides): "This is a spreadsheet or a presentation, not a Word file."
        case .notWord(.webPage): "This is a web page, not a Word file."
        case .notWord(.unknown): "This is not a Word file."
        case .passwordProtected: "This file is protected with a password."
        case .cutOff: "The end of this file is missing."
        case .damaged: "This file is damaged."
        case .tooLarge: "This file is too large to open."
        case .notFountain: "This is not a Fountain file."
        }
    }

    /// What to do next. A menu is named only where its name is certain.
    public var suggestion: String {
        switch self {
        case .unreadable: "Check that it is still there and that you may open it, then try again."
        case .empty: "Look for another copy of it."
        case .notWord(.olderWord): "Open it in Word or Pages, save it as a new Word file, and open that one here."
        case .notWord(.richText): "Open it in Word or TextEdit, save it as a Word file, and open that one here."
        case .notWord(.openDocument): "Open it in the app it was made with, save it as a Word file, and open that one here."
        case .notWord(.webPage): "Open it in Word, save it as a Word file, and open that one here."
        case .notWord(.pages): "Open it in Pages and choose File, Export To, Word. Then open the new file here."
        case .notWord(.googleDocs): "Open it in Google Docs and choose File, Download, Microsoft Word. Then open the new file here."
        case .notWord(.scrivener): "Open it in Scrivener, choose File, Compile, and compile for Microsoft Word. Then open the new file here."
        case .notWord(.pdf): "Look for the document it was made from. The pages of a PDF no longer say where paragraphs and chapters begin."
        case .notWord(.spreadsheetOrSlides): "Choose the Word file that holds your text."
        case .notWord(.unknown): "If another app made it, look there for a way to export or save it as a Word file, and open that one here."
        case .passwordProtected: "Open it in Word, remove the password, save a copy, and open the copy here."
        case .cutOff: "Download or copy it again. If that does not help, look for an older copy."
        case .damaged: "Open it in Word, which can sometimes repair it, save a copy, and open the copy here."
        case .tooLarge: "Open it in Word, split it into smaller files, and open them one at a time."
        case .notFountain: "Fountain files are plain text. If another app made this one, look there for a way to export it as Fountain."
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
    /// Files inside files.
    var nesting = 3

    static let standard = ReadingLimits()
}
