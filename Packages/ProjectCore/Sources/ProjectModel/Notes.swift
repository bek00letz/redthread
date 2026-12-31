import Foundation

// Footnotes have no number in the file. They are counted through the whole book, in reading order, as Word counts
// them too.

extension ProjectSection {
    public var noteCount: Int {
        blocks.reduce(0) { count, block in
            count + block.inlines.count { if case .footnote = $0 { true } else { false } }
        }
    }

    /// A footnote and where its number stands in the section's text.
    public func footnote(_ id: FootnoteID) -> (note: Footnote, position: Int)? {
        var position = 0
        for block in blocks {
            var offset = position
            for inline in block.inlines {
                if case .footnote(let note) = inline, note.id == id { return (note, offset) }
                offset += inline.length
            }
            position += block.length + 1
        }
        return nil
    }
}

extension Project {
    /// Changes the words of a footnote. Its place and its identity stay.
    public mutating func setFootnote(_ id: FootnoteID, to content: [TextBlock], in section: SectionID) throws {
        var isFound = false
        func changed(_ blocks: [TextBlock]) -> [TextBlock] {
            blocks.map { block in
                let inlines = block.inlines.map { inline -> Inline in
                    guard case .footnote(let note) = inline, note.id == id else { return inline }
                    isFound = true
                    return .footnote(Footnote(id: id, content: content, extras: note.extras))
                }
                return inlines == block.inlines ? block : TextBlock(header: block.header, inlines: inlines)
            }
        }
        try edit(section) { section in
            section.setContent(
                opening: changed(section.opening),
                scenes: section.scenes.map { ProjectScene(header: $0.header, blocks: changed($0.blocks)) }
            )
            return nil
        }
        if !isFound { throw EditError.noSuchNote }
    }
}
