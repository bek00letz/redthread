import Foundation
import ProjectFile
import ProjectSession

/// Something the author should know, in the bar above the page.
struct Message: Equatable {
    /// Why a window opened that the author did not ask for.
    enum Note: Equatable {
        /// Writing from this Mac, for a file that was changed elsewhere.
        case keptApart(String)
        case fileMissing(String)
    }

    enum Action: Equatable {
        case goBack, saveCopy, tryAgain, saveNow, lookOver, whereWasI
        case showInFinder(URL)

        var title: String {
            switch self {
            case .goBack: "Go back to last save"
            case .saveCopy: "Save a copy…"
            case .tryAgain: "Try again"
            case .saveNow: "Save…"
            case .lookOver: "Look it over"
            case .whereWasI: MainMenu.lastPlaces
            case .showInFinder: "Show in Finder"
            }
        }
    }

    var symbol: String
    var text: String
    var action: Action?
    var isDismissable = true
    /// A problem stays until it is solved. Everything else can be put away.
    var isProblem = false

    static func saveFailed(_ problem: MessageError) -> Message {
        Message(
            symbol: "exclamationmark.triangle", text: "\(problem.title). \(problem.advice)",
            action: problem.needsCopy ? .saveCopy : .tryAgain, isDismissable: false, isProblem: true
        )
    }

    static let journalStopped = Message(
        symbol: "exclamationmark.triangle",
        text: "Your latest writing can’t be kept safe on this Mac. The disk may be full. Free some space, then save.",
        action: .saveNow, isDismissable: false, isProblem: true
    )

    static func readOnly(_ reason: ProjectPackage.Access.Reason) -> Message {
        let text = switch reason {
        case .newerFormat:
            "This project was made with a newer version of \(Product.name). You can read it here. Update the app to write in it."
        case .unreadableManifest:
            "Part of this file is damaged, so it’s open for reading only. Nothing in it has been changed."
        case .unreadableProject:
            "The order of this project can’t be read. Its text is under Not placed. It’s open for reading only, and nothing has been changed."
        }
        return Message(symbol: "lock", text: text, isDismissable: false)
    }

    static func note(_ note: Note) -> Message {
        switch note {
        case .keptApart(let name):
            Message(
                symbol: "doc.on.doc",
                text: "“\(name)” was changed somewhere else, so your unsaved writing from this Mac is here, as a project of its own.",
                action: .saveNow
            )
        case .fileMissing(let name):
            Message(
                symbol: "questionmark.folder",
                text: "“\(name)” isn’t where it was. This is your writing as this Mac last had it.", action: .saveNow
            )
        }
    }

    static func replaced(_ count: Int, isRemoved: Bool = false) -> Message {
        Message(
            symbol: "checkmark.circle",
            text: "\(count == 1 ? "1 place was" : "\(count.formatted()) places were") \(isRemoved ? "removed" : "replaced"). What was there before is under Older versions."
        )
    }

    static func versionSaved(_ name: String) -> Message {
        Message(
            symbol: "checkmark.circle",
            text: name.isEmpty ? "The version is saved. It’s under Older versions." : "\(Quoted.name(name)) is saved. It’s under Older versions."
        )
    }

    /// Quiet, because nothing has to be done about it.
    static func arrived(_ words: String) -> Message { Message(symbol: "doc.text", text: words, action: .lookOver) }

    /// After a while away. Only a date, because nobody needs to be told how long that is.
    static func absence(since day: String) -> Message {
        Message(symbol: "bookmark", text: "You last wrote here on \(day).", action: .whereWasI)
    }

    /// What was pasted is here, except for this.
    static func leftBehind(_ words: String) -> Message { Message(symbol: "doc.on.clipboard", text: words) }

    static let noRoomBeside = Message(
        symbol: "rectangle.split.2x1", text: "A second page fits once the window is wider or the text is smaller."
    )

    static let rearranged = Message(
        symbol: "checkmark.circle", text: "The chapters and scenes are changed. The book as it was before is under Older versions."
    )

    static func exported(_ name: String, _ url: URL) -> Message {
        Message(symbol: "checkmark.circle", text: "\(Quoted.name(name)) is saved as a Word file.", action: .showInFinder(url))
    }

    static let broughtBack = Message(
        symbol: "clock.arrow.circlepath", text: "Your latest writing wasn’t saved last time. It’s back.", action: .goBack
    )

    /// What was wrong with the file, in one sentence. Repairs that cost nothing are not worth an interruption.
    static func notices(_ notices: [Notice]) -> Message? {
        func count(_ kinds: Set<Notice.Kind>) -> Int { Set(notices.filter { kinds.contains($0.kind) }.map(\.path)).count }
        let lost = count([.missing, .damaged])
        if lost > 0 {
            let parts = lost == 1 ? "One part of this project" : "\(lost) parts of this project"
            return Message(symbol: "exclamationmark.triangle", text: "\(parts) can’t be read. The rest is here, and what can’t be read is kept in the file.")
        }
        if count([.notInOutline]) > 0 {
            return Message(symbol: "tray", text: "Some text had lost its place in the project. It’s under Not placed.")
        }
        if count([.changedOutside]) > 0 {
            return Message(symbol: "info.circle", text: "Something other than \(Product.name) changed this file. Its text is shown as it is now.")
        }
        return nil
    }
}

/// An error in plain words, with what to do next.
nonisolated struct MessageError: LocalizedError, Equatable {
    var title: String
    var advice: String
    /// Trying again can't work. A copy somewhere else can.
    var needsCopy = false
    /// The file is not at its address.
    var isMissing = false

    var errorDescription: String? { title }
    var recoverySuggestion: String? { advice }

    init(title: String, advice: String, needsCopy: Bool = false, isMissing: Bool = false) {
        self.title = title
        self.advice = advice
        self.needsCopy = needsCopy
        self.isMissing = isMissing
    }

    init(opening error: any Error, name: String) {
        title = "“\(name)” can’t be opened"
        advice = switch error {
        case PackageError.notAProject: "It isn’t a \(Product.name) project, or what makes it one is missing."
        case CocoaError.fileReadNoPermission: "You don’t have permission to read it. You can change that in the Finder, under Get Info."
        case CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile: "It isn’t there any more. It may have been moved or deleted."
        default: "Something went wrong while reading it. The file has not been changed."
        }
    }

    init(saving error: any Error, name: String) {
        title = "“\(name)” can’t be saved"
        switch error {
        case PackageError.changedOnDisk:
            advice = "It was changed somewhere else. Save a copy to keep both."
            needsCopy = true
        case PackageError.fileIsGone:
            advice = "Its file was moved or deleted. Save a copy to keep your writing."
            needsCopy = true
        case CocoaError.fileWriteOutOfSpace: advice = "The disk is full. Free some space and try again."
        case CocoaError.fileWriteNoPermission, CocoaError.fileWriteVolumeReadOnly:
            advice = "You can’t write in that folder. Save a copy somewhere else."
            needsCopy = true
        default: advice = "Your writing is safe on this Mac. Try again, or save a copy somewhere else."
        }
    }
}
