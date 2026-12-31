import Foundation
import ProjectModel

/// The same project with other paragraphs, those in notes and captions included, however deep they are.
extension Project {
    /// - Parameter change: gets a paragraph, the language of what is around it, and how many notes and captions it is in.
    package func changingBlocks(_ change: (TextBlock, _ outer: LanguageTag, _ depth: Int) -> TextBlock) throws -> Project {
        func changed(_ blocks: [TextBlock], _ outer: LanguageTag, _ depth: Int) -> [TextBlock] {
            blocks.map { block in
                let block = change(block, outer, depth), own = block.header.language ?? outer
                return TextBlock(header: block.header, inlines: block.inlines.map { inline in
                    switch inline {
                    case .footnote(let note): return .footnote(Footnote(id: note.id, content: changed(note.content, own, depth + 1), extras: note.extras))
                    case .picture(var picture):
                        picture.caption = changed(picture.caption, own, depth + 1)
                        return .picture(picture)
                    default: return inline
                    }
                })
            }
        }
        var project = self
        for section in sections.values {
            let outer = section.header.language ?? language
            try project.setSection(ProjectSection(
                header: section.header, opening: changed(section.opening, outer, 0),
                scenes: section.scenes.map { ProjectScene(header: $0.header, blocks: changed($0.blocks, outer, 0)) }
            ))
        }
        return project
    }

    /// What the random book holds of scripts, as the kind of paragraph it would otherwise be.
    package func withoutScript() throws -> Project {
        let script: Set<BlockKind> = [.sceneHeading, .action, .cue, .dialogue, .parenthetical, .transition, .stageDirection]
        return try changingBlocks { block, _, _ in
            var header = block.header
            if script.contains(header.kind) { header.kind = .paragraph }
            return TextBlock(header: header, inlines: block.inlines)
        }
    }

    /// Everything in the language of the project.
    package func inOneLanguage() throws -> Project {
        var project = try changingBlocks { block, _, _ in
            var header = block.header
            header.language = nil
            return TextBlock(header: header, inlines: block.inlines.map { inline in
                guard case .text(let words, var marks) = inline else { return inline }
                marks.language = nil
                return .text(words, marks)
            })
        }
        for id in project.outline.all { try project.updateSection(id) { $0.language = nil } }
        return project
    }

    /// Notes and captions, but nothing further inside them.
    package func withoutNotesInNotes() throws -> Project {
        try changingBlocks { block, _, depth in
            depth == 0 ? block : TextBlock(header: block.header, inlines: block.inlines.filter { !$0.isElement })
        }
    }

    /// The same languages, said by every paragraph for itself instead of taken from what is around it.
    package func namingLanguages() throws -> Project {
        try changingBlocks { block, outer, _ in
            var header = block.header
            header.language = header.language ?? outer
            return TextBlock(header: header, inlines: block.inlines)
        }
    }
}

extension Book {
    /// A book in English with one footnote in Turkish. Everything inside it says nothing about its language. The words are
    /// told apart by their beginning, and each has an i, which has a dot in Turkish capitals.
    package static func withNestedNotes(_ language: LanguageTag = "tr") throws -> Book {
        var book = Book()
        func block(_ words: String, _ kind: BlockKind = .cue, _ inner: Inline...) -> TextBlock {
            TextBlock(header: BlockHeader(id: book.ids.make(), kind: kind), inlines: [.text(ExactString(words), .none)] + inner)
        }
        func note(_ blocks: TextBlock...) -> Inline { .footnote(Footnote(id: book.ids.make(), content: blocks)) }
        func picture(_ blocks: TextBlock...) -> Inline { .picture(Picture(id: book.ids.make(), asset: AssetName(data: Data("0".utf8), fileExtension: "png")!, caption: blocks)) }
        let inNote = note(block("noteinnote", .cue, note(block("noteinthat"))))
        let inCaption = picture(block("captioninnote", .cue, note(block("noteincaption")), picture(block("captionincaption"))))
        var outer = block("outernote", .paragraph, inNote, inCaption)
        outer.header.language = language
        var shown = block("outercaption", .paragraph, picture(block("innercaption", .cue, note(block("noteininner")))))
        shown.header.language = language
        try book.add("The inn", .chapter, [[block("in the text", .paragraph, note(outer), picture(shown)), block("inside")]])
        return book
    }

    /// What stands in those that don't say it, as written.
    package static let nested = [
        "noteinnote", "noteinthat", "captioninnote", "noteincaption", "captionincaption", "innercaption", "noteininner",
    ]
    package static let turkish = Locale(identifier: "tr")
}
