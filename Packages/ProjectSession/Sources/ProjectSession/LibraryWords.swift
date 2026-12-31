import Foundation
import ProjectModel

/// What went wrong and what to do next, in plain words.
public struct Explanation: Hashable, Sendable {
    public let title: String
    public let advice: String

    public init(_ title: String, _ advice: String) {
        self.title = title
        self.advice = advice
    }
}

/// Names inside sentences.
public enum Quoted {
    /// In quotation marks. A name written from right to left keeps to itself, or it would drag the marks and the words
    /// after it to the wrong side.
    public static func name(_ name: String) -> String {
        let turns = name.unicodeScalars.contains { Direction.isRightToLeft($0) == true }
        return turns ? "“\u{2068}\(name)\u{2069}”" : "“\(name)”"
    }
}

extension LibraryProject {
    /// What to call it: its title, else the name of its file.
    public var shownTitle: String {
        let title = SectionNames.line(title)
        if !title.isEmpty { return title }
        return url?.deletingPathExtension().lastPathComponent ?? "Untitled"
    }

    /// One project of the list in words. Every state has its own, so no trouble goes unsaid.
    public struct Words: Hashable, Sendable {
        public struct Note: Hashable, Sendable {
            public enum Kind: Hashable, Sendable { case place, cloud, readOnly, unnamed, kept, problem }
            public let kind: Kind
            public let text: String
        }

        /// The one thing that helps, offered in the row itself.
        public enum Remedy: Hashable, Sendable { case find, tryAgain, openCopy }

        public let title: String
        /// Where the author was. Nil when that is not known.
        public let place: String?
        /// The word count and when it was last worked on.
        public let facts: String
        public let notes: [Note]
        public let remedy: Remedy?
    }

    /// - Parameter app: what the app is called.
    public func words(app: String, now: Date = .now) -> Words {
        var facts: [String] = [], notes: [Words.Note] = []
        if let words { facts.append(words == 0 ? "No words yet" : words == 1 ? "1 word" : "\(words.formatted()) words") }
        if let date = lastWorkedOn { facts.append(Self.words(for: date, now: now)) }
        if let note = stateNote(app) { notes.append(note) }
        if let note = unsavedNote { notes.append(note) }
        if let folder, !isMissing {
            if let movedFrom {
                let name = movedFrom.deletingPathExtension().lastPathComponent, before = movedFrom.deletingLastPathComponent()
                let isRenamed = before.path == url?.deletingLastPathComponent().path
                notes.append(.init(kind: .place, text: isRenamed
                    ? "Its file was called \(Quoted.name(name)) before."
                    : "Its file moved from \(Quoted.name(before.lastPathComponent)) to \(Quoted.name(folder))."))
            }
            if hasTwin, let url {
                let name = Quoted.name(url.deletingPathExtension().lastPathComponent)
                notes.append(.init(kind: .place, text: "There are two files of this project. This one is \(name), in \(Quoted.name(folder))."))
            }
        }
        return Words(
            title: shownTitle, place: lastSection.map { "You were in \(Quoted.name($0))" },
            facts: facts.joined(separator: " · "), notes: notes, remedy: remedy
        )
    }

    public var isMissing: Bool { if case .missing = state { true } else { false } }

    private var folder: String? { url?.deletingLastPathComponent().lastPathComponent }

    private var remedy: Words.Remedy? {
        if opensCopy { return .openCopy }
        if isOnlyWriting { return .tryAgain }
        return switch state {
        case .missing: .find
        case .notReadable: .tryAgain
        case .notCheckedYet, .here, .unnamed, .notDownloaded, .newer, .damaged: nil
        }
    }

    private func stateNote(_ app: String) -> Words.Note? {
        switch state {
        case .notCheckedYet, .here: nil
        case .unnamed: .init(kind: .unnamed, text: "It has no name yet, so it’s kept in the app.")
        case .notDownloaded: .init(kind: .cloud, text: "It’s in iCloud and downloads when you open it.")
        case .newer: .init(kind: .readOnly, text: "Made with a newer version of \(app). You can read it here, but not write in it.")
        case .damaged(.parts(let count)):
            .init(kind: .problem, text: count == 1
                ? "One part of it can’t be read. You can write in the rest."
                : "\(count) parts of it can’t be read. You can write in the rest.")
        case .damaged(.readOnly): .init(kind: .problem, text: "It’s damaged. You can read the text, but not write in it.")
        case .damaged(.everything): .init(kind: .problem, text: "It’s damaged, and nothing in it can be read.")
        case .missing(let missing): .init(kind: .problem, text: Self.words(for: missing, at: url))
        case .notReadable: .init(kind: .problem, text: "It can’t be read right now. Its drive may be busy.")
        }
    }

    private var unsavedNote: Words.Note? {
        guard let unsaved else { return nil }
        let what = unsaved.isNews ? "This Mac has unsaved writing for it" : "This Mac still has it as it was last saved"
        if !unsaved.isReadable {
            return .init(kind: .problem, text: "\(what), but that can’t be read right now. It’s kept.")
        }
        if opensCopy {
            if isOnlyWriting, state == .here { return .init(kind: .kept, text: "\(what). Open its file to get it, or open a copy.") }
            return .init(kind: .kept, text: "\(what). You can open that as a copy.")
        }
        return .init(kind: .kept, text: "\(what). It comes back when you open it.")
    }

    static func words(for missing: Missing, at url: URL?) -> String {
        switch missing {
        case .gone: return "It isn’t where it was. It may have been moved or deleted."
        case .driveIsAway:
            let parts = url?.pathComponents ?? []
            guard parts.count > 2, parts[1] == "Volumes" else { return "It’s on a drive that isn’t connected." }
            return "It’s on \(Quoted.name(parts[2])), which isn’t connected."
        case .inTrash: return "It’s in the Trash. Put it back in the Finder to open it."
        case .replaced: return "Another project is in its place now."
        case .notAllowed: return "The Mac needs you to choose this file again before it can be opened."
        }
    }

    /// The day in the way people say it. The time matters only while it was a moment ago.
    static func words(for date: Date, now: Date) -> String {
        let formatter = DateFormatter(), calendar = Calendar.current
        formatter.doesRelativeDateFormatting = true
        formatter.dateStyle = .long
        let isRecent = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day.map { $0 < 2 }
        formatter.timeStyle = isRecent == true ? .short : .none
        return formatter.string(from: date)
    }
}

extension LibraryFailure {
    /// - Parameters:
    ///   - name: the project it is about.
    ///   - app: what the app is called.
    public func words(about name: String, app: String) -> Explanation {
        let name = Quoted.name(name)
        return switch self {
        case .notInTheList: Explanation("\(name) isn’t in the list any more", "Nothing was changed. You can add it again.")
        case .hasNoName:
            Explanation("\(name) has no name yet", "It’s only in the app, so it can’t leave the list. Open it and save it first.")
        case .isOpen: Explanation("\(name) is open", "Close its window first, then try again.")
        case .isElsewhere(let url):
            Explanation("\(name) has moved", "Its file is in \(Quoted.name(url.deletingLastPathComponent().lastPathComponent)) now. Nothing was changed.")
        case .missing(let missing): Explanation("\(name) isn’t there", LibraryProject.words(for: missing, at: nil))
        case .notAProject: Explanation("\(name) isn’t a \(app) project", "Choose a file that was made with \(app). This one was not changed.")
        case .notReadable: Explanation("\(name) can’t be read right now", "Its drive may be busy, or it’s being saved. Try again in a moment.")
        case .cannotTrash: Explanation("\(name) can’t be moved to the Trash", "The file is still where it was. You can try again in the Finder.")
        case .isAnother(let other): Explanation("That’s another project", "The file you chose is \(Quoted.name(other)), not \(name). Nothing was changed.")
        case .cannotCopy:
            Explanation("\(name) can’t be copied", "The disk may be full. Free some space, then try again. The writing is still kept.")
        case .cannotDownload: Explanation("\(name) can’t be downloaded", "Check the internet connection, then try again. The file is still in iCloud.")
        }
    }
}
