import ProjectSession
import WordFiles

/// The words around saving a book as a Word file or a Fountain file.
extension WordExport {
    /// Said before saving, whatever is ticked.
    public static let neverIncluded = "Never included: anything under Not placed, older versions, and the record of people, places and questions."
}

extension WordReport {
    /// What the author could not expect to be missing. Nil if the file has all of the book.
    /// - Parameter name: that of the new file.
    public func surprises(in name: String) -> Explanation? {
        let lines = lines(.leftOut).filter { !Self.expected.contains($0.subject) }
        if lines.isEmpty { return nil }
        return Explanation(
            "\(Quoted.name(name)) is saved, but not everything is in it", (lines.map(\.sentence) + ["Your book here is unchanged."]).joined(separator: " ")
        )
    }

    /// Left out by choice, or with nothing in them to miss.
    private static let expected: Set<WordReport.Subject> = [
        .unplacedSections, .unwrittenScenes, .emptySections, .sceneTitles, .privateNotes, .privateDecisions, .storyRecord,
    ]
}
