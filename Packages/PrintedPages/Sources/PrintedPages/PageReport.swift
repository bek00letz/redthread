import Foundation

/// What pages or an e-book don't show, or show in another way. Nothing is left out without a line here.
public struct PageReport: Hashable, Sendable {
    public enum Place: Hashable, Sendable { case pages, eBook }

    public enum Subject: Hashable, Sendable, CaseIterable {
        case missingSections, unreadablePictures, removedPictures, picturesInNotes, unknownElements
        case scripts, unknownKinds, unknownStyles, missingFont, links, nestedNotes, invisibleCharacters
        case unplacedSections, sceneTitles, emptySections

        /// For one, and for many. "#" is the number.
        func words(_ place: Place) -> (one: String, many: String) {
            let isPaper = place == .pages, there = isPaper ? "on the pages" : "in the e-book"
            return switch self {
            case .missingSections: ("One chapter hasn’t arrived on this Mac yet, so it isn’t \(there).", "# chapters haven’t arrived on this Mac yet, so they aren’t \(there).")
            case .unreadablePictures: ("One picture isn’t \(there), because its file is missing or damaged.", "# pictures aren’t \(there), because their files are missing or damaged.")
            case .removedPictures: ("One picture was removed from the project earlier. Only its caption is \(there).", "# pictures were removed from the project earlier. Only their captions are \(there).")
            case .picturesInNotes: ("One picture inside a footnote isn’t shown.", "# pictures inside footnotes aren’t shown.")
            case .unknownElements: ("Something from a newer version of the app isn’t shown.", "# things from a newer version of the app aren’t shown.")
            case .scripts:
                isPaper ? ("The script has plain pages, not yet those of its trade.", "The script has plain pages, not yet those of its trade.")
                    : ("The script looks plain, not yet as it does in its trade.", "The script looks plain, not yet as it does in its trade.")
            case .unknownKinds: ("One paragraph of a kind this version doesn’t know looks like ordinary text.", "# paragraphs of a kind this version doesn’t know look like ordinary text.")
            case .unknownStyles: ("One text style this version doesn’t know isn’t shown. The words are there.", "# text styles this version doesn’t know aren’t shown. The words are there.")
            case .missingFont: ("The font of the pages isn’t on this Mac, so another one stands in and pages may end elsewhere.", "Fonts of the pages aren’t on this Mac, so others stand in and pages may end elsewhere.")
            case .links:
                isPaper ? ("The address of one link isn’t printed. Its words are there.", "The addresses of # links aren’t printed. Their words are there.")
                    : ("One link leads nowhere, because its address isn’t one of the web. Its words are there.", "# links lead nowhere, because their addresses aren’t ones of the web. Their words are there.")
            case .nestedNotes: ("One footnote inside another follows it.", "# footnotes inside others follow them.")
            case .invisibleCharacters: ("One invisible character is left out.", "# invisible characters are left out.")
            case .unplacedSections: ("What is under Not placed stays home.", "What is under Not placed stays home.")
            case .sceneTitles: ("One scene title isn’t shown.", "# scene titles aren’t shown.")
            case .emptySections: ("One empty chapter is left out.", "# empty chapters are left out.")
            }
        }

        /// Something of the book is missing, and whoever hands it to somebody should know first.
        public var isLoss: Bool { [.missingSections, .unreadablePictures, .removedPictures, .picturesInNotes, .unknownElements].contains(self) }
    }

    public struct Line: Hashable, Sendable, Identifiable {
        public let subject: Subject
        let place: Place
        public fileprivate(set) var count: Int
        /// What it is about, where there are words for it.
        public fileprivate(set) var texts: [String]
        public var id: Subject { subject }

        /// Can be shown as it is.
        public var sentence: String {
            count == 1 ? subject.words(place).one : subject.words(place).many.replacingOccurrences(of: "#", with: count.formatted(.number))
        }
    }

    private let place: Place
    private var found: [Subject: Line] = [:]

    package init(_ place: Place = .pages) { self.place = place }

    /// Losses first.
    public var lines: [Line] { Subject.allCases.compactMap { found[$0] } }
    public var hasLosses: Bool { found.keys.contains(where: \.isLoss) }
    /// What whoever prints or sends the pages should know first, in one piece.
    public var losses: String? {
        let lines = lines.filter(\.subject.isLoss)
        return lines.isEmpty ? nil : lines.map(\.sentence).joined(separator: " ")
    }
    public func count(_ subject: Subject) -> Int { found[subject]?.count ?? 0 }

    package mutating func add(_ subject: Subject, count: Int = 1, _ text: String = "") {
        guard count > 0 else { return }
        found[subject, default: Line(subject: subject, place: place, count: 0, texts: [])].count += count
        if !text.isEmpty { found[subject]?.texts.append(text) }
    }
}
