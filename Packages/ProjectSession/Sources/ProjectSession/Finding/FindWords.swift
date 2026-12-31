import Foundation

extension BookSearch {
    /// How many were found, or which of them this is. Nothing while nothing is looked for.
    public var status: String {
        if query.isEmpty { return "" }
        if isLate { return "Looking…" }
        if result.matches.isEmpty { return result.query == query ? "Nothing found" : "" }
        let count = result.matches.count.formatted()
        return current.map { "\(($0 + 1).formatted()) of \(count)" } ?? "\(count) found"
    }

    /// Where the current one is, if it is not simply in the text: "Footnote 3".
    public var placeOfCurrent: String? {
        guard let current, let match = currentMatch else { return nil }
        return result.chapter(ofMatch: current)?.place(of: match)
    }

    /// Why nothing was found, as far as that can be known.
    /// - Parameter place: where it was looked for, such as "this project".
    public func nothingFound(in place: String) -> String {
        let on = [query.matchesCase ? "Match case" : nil, query.wholeWords ? "Whole words" : nil].compactMap { $0 }
        let words = "\(Quoted.name(Self.short(query.words))) isn’t in \(place)."
        return on.isEmpty ? words : "\(words) \(on.joined(separator: " and ")) \(on.count == 1 ? "is" : "are") on."
    }

    /// What the version from before a replacement is called.
    public var versionName: String { "Before \(isRemoving ? "removing" : "replacing") \(Quoted.name(Self.short(query.words)))" }

    /// What the buttons and Undo call it.
    public var verb: String { isRemoving ? "Remove" : "Replace" }

    nonisolated fileprivate static func short(_ words: String) -> String {
        let line = SectionNames.line(words)
        // Only spaces are looked for, and those are seen best as they are.
        if line.isEmpty { return words }
        return line.count > 40 ? line.prefix(40).trimmingCharacters(in: .whitespaces) + "…" : line
    }
}

extension ReplacePlan {
    /// What will happen, in one line: "“tide” becomes “wave”, “Tide” becomes “Wave”".
    public var summary: String {
        if result.matches.isEmpty { return "" }
        let all = spellings
        if all.isEmpty { return "Everything already reads like that." }
        let shown = all.prefix(4).map { old, new in
            let old = Quoted.name(BookSearch.short(old))
            return new.isEmpty ? "\(old) is removed" : "\(old) becomes \(Quoted.name(BookSearch.short(new)))"
        }
        let rest = all.count - shown.count
        return shown.joined(separator: ", ") + (rest > 0 ? ", and \(rest) more" : "")
    }
}
