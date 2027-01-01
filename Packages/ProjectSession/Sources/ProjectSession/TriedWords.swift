import ProjectModel

/// A section as it would read with other words in one place, to be judged among the words around it.
///
/// Like `MarkedSection` it is only to look at and must never become part of a project. Unlike there, nothing that goes is in it:
/// a sentence can only be judged when it reads as one.
public struct TriedWords: Hashable, Sendable {
    /// The section with the other words in it.
    public let section: ProjectSection
    /// The author's own. If the project has another by now, this is about something else.
    public let own: ProjectSection
    /// Where the words in question are, and what stands there instead. Characters as `ProjectSection.length` counts them.
    public let ownRange: Range<Int>, range: Range<Int>
    /// Which of the author's words would go, in `own`, and which are new, in `section`.
    public let going: [Range<Int>], new: [Range<Int>]

    public init(_ section: ProjectSection, insteadOf own: ProjectSection, at range: Range<Int>, was ownRange: Range<Int>, new: [Range<Int>], going: [Range<Int>]) {
        (self.section, self.own, self.range, self.ownRange, self.new, self.going) = (section, own, range, ownRange, new, going)
    }

    /// Where a character of `section` is in the author's own text. Inside the words, the nearest there is.
    public func ownPosition(of position: Int) -> Int {
        if position >= range.upperBound { return position - range.upperBound + ownRange.upperBound }
        return min(position, max(ownRange.lowerBound, ownRange.upperBound - 1))
    }
}
