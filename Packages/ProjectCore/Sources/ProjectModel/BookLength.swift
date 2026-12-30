extension Outline {
    /// What counts towards the length of the book: the manuscript, without front and back matter or what is not placed.
    package var counted: [SectionID] { self[.body].flatMap(\.all) }
}

extension Project {
    /// How long the book is, for the library, its versions, the sidebar and the target alike.
    public var wordCount: Int { outline.counted.reduce(0) { $0 + (sections[$1]?.wordCount ?? 0) } }
}
