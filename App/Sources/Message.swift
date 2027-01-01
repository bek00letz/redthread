import Foundation
import ProjectFile
import ProjectModel
import ProjectSession

/// Something the author should know, in the bar above the page.
struct Message: Equatable {
    /// Why a window opened that the author did not ask for.
    enum Note: Equatable {
        /// Writing from this Mac, for a file that was changed elsewhere or belongs to another copy.
        case keptApart(String)
        case fileMissing(String)
        /// The author asked for a copy of writing whose file isn't here.
        case copyOfUnsaved(String)
    }

    enum Action: Equatable {
        case goBack, saveCopy, keepWhatIsHere, tryAgain, saveNow, lookOver, whereWasI, stopPages
        case showInFinder(URL)
        case openCopy(UnsavedWriting)
        case openCard(ItemID)

        var title: String {
            switch self {
            case .goBack: "Go back to last save"
            case .saveCopy: "Save a copy…"
            case .keepWhatIsHere: "Keep what is here"
            case .tryAgain: "Try again"
            case .saveNow: "Save…"
            case .lookOver: "Look it over"
            case .whereWasI: MainMenu.lastPlaces
            case .stopPages: "Cancel"
            case .showInFinder: "Show in Finder"
            case .openCopy: "Open a copy"
            case .openCard: "Show the card"
            }
        }
    }

    /// How it behaves towards someone who writes. There is no default, because every message has to decide. The table in
    /// docs/APP.md lists them.
    var kind: MessageKind
    var symbol: String
    var text: String
    var action: Action?
    var isDismissable = true
    /// A problem stays until it is solved. Everything else can be put away.
    var isProblem = false
    /// Something goes on that will end by itself.
    var isUnderWay = false

    static func saveFailed(_ problem: MessageError) -> Message {
        Message(
            kind: .risk, symbol: "exclamationmark.triangle", text: "\(problem.title). \(problem.advice)",
            action: problem.needsCopy ? .saveCopy : .tryAgain, isDismissable: false, isProblem: true
        )
    }

    /// The author wrote in a part that something is still to come for.
    static func heldUp(_ name: String) -> Message {
        Message(
            kind: .risk, symbol: "exclamationmark.triangle",
            text: "\(Quoted.name(name)) can’t be saved yet, because a newer one of a part you wrote in may be on its way. Keep what is here to save it now.",
            action: .keepWhatIsHere, isDismissable: false, isProblem: true
        )
    }

    /// The author had stopped waiting.
    static func cameAfterAll(_ count: Int, isVersion: Bool) -> Message {
        let isOne = count == 1, came = isOne ? "A newer part has arrived after all" : "\(count.formatted()) newer parts have arrived after all"
        return Message(kind: .news, symbol: "clock", text: isVersion
            ? "\(came). What you had kept is under Older versions."
            : "\(came), in place of \(isOne ? "the one" : "those") you had kept.")
    }

    static let journalStopped = Message(
        kind: .losing, symbol: "exclamationmark.triangle",
        text: "Your latest writing can’t be kept safe on this Mac. The disk may be full. Free some space, then save.",
        action: .saveNow, isDismissable: false, isProblem: true
    )

    /// Neither the file nor this Mac's own copy can be written. This is the only moment in which quitting would lose something.
    static func nothingWorks(_ problem: MessageError) -> Message {
        Message(
            kind: .losing, symbol: "exclamationmark.triangle",
            text: "\(problem.title), and your latest writing can’t be kept on this Mac either. Free some space, or save a copy on another drive.",
            action: .saveCopy, isDismissable: false, isProblem: true
        )
    }

    static func inTrash(_ name: String) -> Message {
        Message(
            kind: .risk, symbol: "trash", text: "\(Quoted.name(name)) is in the Trash. If you empty the Trash, it’s gone. Save a copy to keep it.",
            action: .saveCopy
        )
    }

    /// Writing from before that isn't here. It is still on this Mac.
    static func waiting(_ waiting: OpenedProject.Waiting) -> Message {
        switch waiting {
        case .unreadable:
            Message(
                kind: .risk, symbol: "exclamationmark.triangle",
                text: "This Mac has unsaved writing for this project that can’t be read right now. It’s kept, and comes back when you open the project again."
            )
        case .noRoom:
            Message(
                kind: .risk, symbol: "exclamationmark.triangle",
                text: "This Mac has unsaved writing for this project, and no room to open it. Free some space, then open the project again."
            )
        case .damaged(let place):
            Message(
                kind: .risk, symbol: "exclamationmark.triangle",
                text: "Part of your unsaved writing is damaged. What could be read is here, and the damaged file is kept.",
                action: .showInFinder(place)
            )
        case .elsewhere(let writing):
            Message(kind: .news, symbol: "clock.arrow.circlepath", text: writing.explanation, action: writing.isReadable ? .openCopy(writing) : nil)
        }
    }

    static func readOnly(_ reason: ProjectPackage.Access.Reason) -> Message {
        let text = switch reason {
        case .newerFormat:
            "This project was made with a newer version of \(Product.name). You can read it here. Update the app to write in it."
        case .unreadableManifest:
            "Part of this file is damaged, so it’s open for reading only. To write in it, save a copy. This file stays as it is."
        case .unreadableProject:
            "The order of this project can’t be read, so its text is under Not placed. To write in it, save a copy. This file stays as it is."
        }
        let canBeCopied = ProjectPackage.Access.readOnly(reason).canBeCopied
        return Message(kind: .risk, symbol: "lock", text: text, action: canBeCopied ? .saveCopy : nil, isDismissable: false)
    }

    static func note(_ note: Note) -> Message {
        switch note {
        case .keptApart(let name):
            Message(
                kind: .news, symbol: "doc.on.doc",
                text: "This is unsaved writing from this Mac that no longer fits \(name.isEmpty ? "its project" : Quoted.name(name)). It’s a project of its own now, so nothing is mixed up.",
                action: .saveNow
            )
        case .fileMissing(let name):
            Message(
                kind: .news, symbol: "questionmark.folder",
                text: "“\(name)” isn’t where it was. This is your writing as this Mac last had it.", action: .saveNow
            )
        case .copyOfUnsaved(let name):
            Message(
                kind: .news, symbol: "doc.on.doc",
                text: "This is a copy of your unsaved writing for \(Quoted.name(name)). The writing itself is kept for that file.", action: .saveNow
            )
        }
    }

    static func replaced(_ count: Int, isRemoved: Bool = false) -> Message {
        Message(
            kind: .news, symbol: "checkmark.circle",
            text: "\(count == 1 ? "1 place was" : "\(count.formatted()) places were") \(isRemoved ? "removed" : "replaced"). What was there before is under Older versions."
        )
    }

    static func renamed(_ old: String, _ new: String, _ count: Int) -> Message {
        let places = count == 1 ? "1 place" : "\(count.formatted()) places"
        return Message(
            kind: .news, symbol: "checkmark.circle",
            text: count == 0 ? "\(Quoted.name(old)) is now \(Quoted.name(new)) on the card." : "\(Quoted.name(old)) is now \(Quoted.name(new)) in \(places). What was there before is under Older versions."
        )
    }

    /// Words of the page, on a card that isn't open.
    static func added(_ words: String, to name: String, _ card: ItemID) -> Message {
        Message(kind: .news, symbol: "checkmark.circle", text: "“\(words)” is on \(name)’s card now.", action: .openCard(card))
    }

    static func versionSaved(_ name: String) -> Message {
        Message(
            kind: .news, symbol: "checkmark.circle",
            text: name.isEmpty ? "The version is saved. It’s under Older versions." : "\(Quoted.name(name)) is saved. It’s under Older versions."
        )
    }

    /// Quiet, because nothing has to be done about it.
    static func arrived(_ words: String) -> Message { Message(kind: .news, symbol: "doc.text", text: words, action: .lookOver) }

    /// After a while away. Only a date, because nobody needs to be told how long that is.
    static func absence(since day: String) -> Message {
        Message(kind: .news, symbol: "bookmark", text: "You last wrote here on \(day).", action: .whereWasI)
    }

    /// What was pasted is here, except for this.
    static func leftBehind(_ words: String) -> Message { Message(kind: .news, symbol: "doc.on.clipboard", text: words) }

    static func madeRoom(_ bytes: Int) -> Message {
        Message(kind: .news, symbol: "checkmark.circle", text: "The project’s file is \(bytes.formatted(.byteCount(style: .file))) smaller.")
    }

    static let pictureRemoved = Message(kind: .news, symbol: "checkmark.circle", text: "The picture is gone from the project and all its versions.")

    /// While the book is read as pages.
    static func missingOnPages(_ words: String) -> Message { Message(kind: .news, symbol: "exclamationmark.triangle", text: words) }

    static let noRoomBeside = Message(
        kind: .news, symbol: "rectangle.split.2x1", text: "A second page fits once the window is wider or the text is smaller."
    )

    static let rearranged = Message(
        kind: .news, symbol: "checkmark.circle", text: "The chapters and scenes are changed. The book as it was before is under Older versions."
    )

    /// - Parameter kind: "Word file", "PDF", "e-book".
    static func exported(_ name: String, _ kind: String, _ url: URL) -> Message {
        Message(kind: .news, symbol: "checkmark.circle", text: "\(Quoted.name(name)) is saved as \(article(kind)) \(kind).", action: .showInFinder(url))
    }

    private static func article(_ kind: String) -> String { kind.hasPrefix("e") ? "an" : "a" }

    /// It waits for a pause and stays, or whoever writes on would send a book with something missing.
    static func savedWithLosses(_ name: String, _ kind: String, _ losses: String, _ url: URL) -> Message {
        Message(kind: .risk, symbol: "exclamationmark.triangle", text: "\(Quoted.name(name)) is saved as \(article(kind)) \(kind). \(losses)", action: .showInFinder(url))
    }

    static func notExported(_ problem: MessageError) -> Message {
        Message(kind: .risk, symbol: "exclamationmark.triangle", text: "\(problem.title). \(problem.exportAdvice)")
    }

    static func pagesUnderWay(_ kind: PageWork.Kind, _ name: String) -> Message {
        let words = switch kind {
        case .laying: "Getting the pages of \(Quoted.name(name)) ready…"
        case .saving(let file): "Making the \(file.name) of \(Quoted.name(name))…"
        case .printing: "Sending \(Quoted.name(name)) to the printer…"
        }
        let symbol = if case .saving = kind { "square.and.arrow.up" } else { "printer" }
        return Message(kind: .news, symbol: symbol, text: words, action: .stopPages, isUnderWay: true)
    }

    static let broughtBack = Message(
        kind: .news, symbol: "clock.arrow.circlepath", text: "Your latest writing wasn’t saved last time. It’s back.", action: .goBack
    )

    /// What was wrong with the file, in one sentence. Repairs that cost nothing are not worth an interruption.
    /// One after the other, because one that is put away must not hide what can be done about another.
    static func notices(_ notices: [Notice]) -> [Message] {
        var messages: [Message] = []
        func count(_ kinds: Set<Notice.Kind>) -> Int { Set(notices.filter { kinds.contains($0.kind) }.map(\.path)).count }
        let lost = count([.missing, .damaged])
        if lost > 0 {
            let parts = lost == 1 ? "One part of this project" : "\(lost) parts of this project"
            messages.append(Message(kind: .risk, symbol: "exclamationmark.triangle", text: "\(parts) can’t be read. The rest is here, and what can’t be read is kept in the file."))
        }
        // One press is for all of them, so one that is late in the other way is counted too.
        let late = count([.stillOnItsWay]) == 0 ? 0 : count([.stillOnItsWay, .notAsListed])
        if late > 0 {
            messages.append(Message(kind: .risk, symbol: "clock", text: late == 1
                ? "One part of this project hasn’t arrived yet, so you see it as this Mac last had it. Keep what is here to write in it now."
                : "\(late) parts of this project haven’t arrived yet, so you see them as this Mac last had them. Keep what is here to write in them now.",
                action: .keepWhatIsHere))
        }
        let older = late > 0 ? 0 : count([.notAsListed])
        if older > 0 {
            messages.append(Message(kind: .risk, symbol: "clock", text: older == 1
                ? "One part of this project may not be the latest. Keep what is here to write in it now."
                : "\(older) parts of this project may not be the latest. Keep what is here to write in them now.",
                action: .keepWhatIsHere))
        }
        if count([.notInOutline]) > 0 {
            messages.append(Message(kind: .news, symbol: "tray", text: "Some text had lost its place in the project. It’s under Not placed."))
        }
        if count([.changedOutside]) > 0 {
            messages.append(Message(kind: .news, symbol: "info.circle", text: "Something other than \(Product.name) changed this file. Its text is shown as it is now."))
        }
        return messages
    }
}

/// An error in plain words, with what to do next.
nonisolated struct MessageError: LocalizedError, Equatable {
    var title: String
    var advice: String
    /// Trying again can't work. A copy somewhere else can.
    var needsCopy = false
    /// Something else changed the file, or a part of it is still on its way.
    var isChanged = false
    /// The file is not at its address.
    var isMissing = false
    /// Another running copy of the app has it.
    var isOpenElsewhere = false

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

    /// For a project without a name.
    init(openingUnnamed error: any Error) {
        title = "This project can’t be opened"
        switch error {
        case OpeningFailure.isOpen:
            advice = "It’s open in another copy of \(Product.name). Go on there, or close it there first."
            isOpenElsewhere = true
        case OpeningFailure.unreadable:
            advice = "Its text is on this Mac but can’t be read right now. It stays in the library, so you can try again later."
        default: advice = "Something went wrong while reading it. Nothing was changed, so you can try again."
        }
    }

    /// The project isn't what couldn't be saved, so a copy of it is no help.
    var exportAdvice: String { needsCopy ? "You can’t write in that folder. Choose another one." : advice }

    init(saving error: any Error, name: String) {
        title = "“\(name)” can’t be saved"
        switch error {
        case PackageError.changedOnDisk:
            advice = "It was changed somewhere else. Save a copy to keep both."
            needsCopy = true
            isChanged = true
        case PackageError.fileIsGone:
            advice = "Its file was moved or deleted. Save a copy to keep your writing."
            needsCopy = true
        case CocoaError.fileWriteOutOfSpace: advice = "The disk is full. Free some space and try again."
        case CocoaError.fileWriteNoPermission, CocoaError.fileWriteVolumeReadOnly:
            advice = "You can’t write in that folder. Save a copy somewhere else."
            needsCopy = true
        default: advice = "Try again, or save a copy somewhere else."
        }
    }
}
