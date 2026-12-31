import Foundation

// A footnote holds paragraphs of words, and pictures. What else is brought to it becomes part of its words, so nothing
// that is pasted there is lost: a note inside it stands in brackets at its place, and a heading or a scene is an ordinary
// paragraph.

extension Fragment {
    /// The same text as a footnote can hold it.
    public var insideNote: Fragment {
        Fragment(origin: origin, language: language, lines: lines.map { line in
            let own = line.header?.language
            let inlines = own.map { language in line.inlines.map { $0.speaking(language) } } ?? line.inlines
            return Line(inlines: inlines.withNotesInBrackets)
        })
    }
}

extension [Inline] {
    /// Every note as words in brackets where its number stood, after a space.
    public var withNotesInBrackets: [Inline] {
        var result: [Inline] = []
        for inline in self {
            guard case .footnote(let note) = inline else {
                if case .picture(var picture) = inline {
                    picture.caption = picture.caption.map { TextBlock(header: $0.header, inlines: $0.inlines.withNotesInBrackets) }
                    result.append(.picture(picture))
                } else {
                    result.append(inline)
                }
                continue
            }
            var inside: [Inline] = []
            for block in note.content where !block.inlines.isEmpty {
                if !inside.isEmpty { inside.append(.text(" ", .none)) }
                inside += block.header.language.map { language in block.inlines.map { $0.speaking(language) } } ?? block.inlines
            }
            if inside.isEmpty { continue }
            result.append(.text(result.endsInSpace ? "[" : " [", .none))
            result += inside.withNotesInBrackets
            result.append(.text("]", .none))
        }
        return result
    }

    private var endsInSpace: Bool {
        guard let last else { return true }
        guard case .text(let text, _) = last else { return false }
        return text.string.last?.isWhitespace ?? true
    }

    /// The words alone, for a place that can hold nothing else. A picture is there with its caption, or else with its
    /// description.
    public var plainWords: String {
        withNotesInBrackets.map { inline in
            switch inline {
            case .text(let text, _): return text.string
            case .picture(let picture):
                let caption = picture.caption.map(\.inlines.plainWords).filter { !$0.isEmpty }.joined(separator: " ")
                let words = caption.isEmpty ? picture.alternativeText.string : caption
                return words.isEmpty ? "" : "[\(words)]"
            case .footnote, .unknown: return ""
            }
        }.joined()
    }
}

extension Project {
    /// A note's content as a section of its own for a moment, because that is what text is cut from and pasted into.
    private func page(of note: FootnoteID, in id: SectionID) throws -> ProjectSection {
        guard let content = sections[id]?.footnote(note)?.note.content else { throw EditError.noSuchNote }
        return ProjectSection(header: SectionHeader(id: SectionID(note.uuid), role: .notes), opening: content)
    }

    public func copy(_ range: Range<Int>, inNote note: FootnoteID, of id: SectionID) throws -> Fragment {
        try page(of: note, in: id).copy(range, origin: self.id, language: language(of: id))
    }

    /// Pastes a fragment into a footnote, by the same rules as into the text.
    public mutating func paste(
        _ fragment: Fragment, replacing range: Range<Int>, inNote note: FootnoteID, of id: SectionID, ids: inout IdentityMaker
    ) throws {
        var page = try page(of: note, in: id), own: [UUID] = []
        for block in page.blocks { block.collectIdentities(into: &own) }
        let context = EditContext(
            elsewhere: Set(collectIdentities()).subtracting(own), trusted: fragment.origin == self.id, language: language(of: id)
        )
        _ = page.replace(range, with: fragment.insideNote, in: context, ids: &ids)
        try setFootnote(note, to: page.opening, in: id)
    }
}
