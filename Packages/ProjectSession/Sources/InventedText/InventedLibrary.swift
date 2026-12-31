#if DEBUG || INVENTED_TEXT
import Foundation
import ProjectFile
import ProjectModel
import ProjectSession

/// Lists for the library that would be hard to bring about with real files.
extension InventedText {
    private static func entry(
        _ title: String, _ state: LibraryProject.State, words: Int? = 48_210, daysAgo: Double = 0, last: String? = "The crossing",
        url: URL? = nil, movedFrom: URL? = nil, hasTwin: Bool = false, hasUnsaved: Bool = false
    ) -> LibraryProject {
        var ids = IdentityMaker(Dice(UInt64(title.unicodeScalars.reduce(7) { $0 &* 31 &+ $1.value })))
        let project: ProjectID = ids.make(), day = Date.now.addingTimeInterval(-daysAgo * 86_400)
        return LibraryProject(
            id: state == .unnamed ? .unnamed(project) : .file(UUID()), project: project, title: title, author: "", form: .novel, words: words,
            changed: day, lastSection: last, opened: day,
            url: state == .unnamed ? nil : url ?? URL(filePath: "/Books/\(title).project"), movedFrom: movedFrom, state: state, hasTwin: hasTwin,
            unsaved: hasUnsaved ? UnsavedWriting(
                id: "\(project)", project: project, address: url, place: .away, isNews: true, isReadable: true, title: title, words: words, changed: day
            ) : nil
        )
    }

    /// Everything the library can say about a project, one of each.
    public static func everyLibraryState() -> [LibraryProject] {
        let kinds: [(String, LibraryProject.State)] = [
            ("The Salt Ferry", .here), ("", .unnamed), ("The Long Tide", .notCheckedYet), ("Nine Chairs", .notDownloaded),
            ("Three Bells", .newer(FormatVersion(major: 9, minor: 0))), ("Low Water", .damaged(.parts(1))), ("High Water", .damaged(.readOnly)),
            ("Slack Water", .damaged(.everything)), ("The Lamp House", .missing(.gone)), ("Lot Nine", .missing(.inTrash)),
            ("A Door with No House", .missing(.replaced)), ("The Sea Wall", .missing(.notAllowed)), ("The Harbour Master", .notReadable),
        ]
        var list = kinds.enumerated().map { entry($1.0, $1.1, words: 1_240 * ($0 + 1), daysAgo: Double($0)) }
        list.append(entry("The Net Shed", .missing(.driveIsAway), daysAgo: 20, url: URL(filePath: "/Volumes/Harbour/The Net Shed.project")))
        list.append(entry("The Breakwater", .missing(.driveIsAway), daysAgo: 20, url: URL(filePath: "/Volumes/Harbour/The Breakwater.project"), hasUnsaved: true))
        list.append(entry("Ledger", .here, daysAgo: 21, url: URL(filePath: "/Books/Ledger.project"), movedFrom: URL(filePath: "/Desk/Ledger.project")))
        list.append(entry("Tide Tables", .here, daysAgo: 22, url: URL(filePath: "/Books/Tide Tables 2.project"), movedFrom: URL(filePath: "/Books/Tide Tables.project")))
        list.append(entry("The Auction", .here, daysAgo: 23, url: URL(filePath: "/Books/The Auction copy.project"), hasTwin: true))
        return list
    }

    public static func manyLibraryProjects(_ count: Int = 200) -> [LibraryProject] {
        (1...count).map { entry("Day \($0)", .here, words: $0 * 311, daysAgo: Double($0 - 1) * 1.7) }
    }

    /// Titles that are hard to set: very long, without a space, from right to left, and none at all.
    public static func unusualLibraryTitles() -> [LibraryProject] {
        [
            entry(longTitle.string, .here, last: longTitle.string),
            entry("המעבורת והמלח", .here, daysAgo: 1, last: "החצייה"),
            entry("عبّارة الملح", .missing(.gone), daysAgo: 2, last: "العبور"),
            entry(String(repeating: "Salzfähren", count: 14), .here, daysAgo: 3, last: nil),
            entry("", .here, words: 0, daysAgo: 4, last: nil, url: URL(filePath: "/Books/Only a file name.project")),
        ]
    }
}
#endif
