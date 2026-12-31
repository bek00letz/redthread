extension Project {
    /// How often the book shows a picture: in the text, also inside footnotes and captions, and on the pinboard.
    public func count(of picture: AssetName) -> Int {
        (board?.pins.count(where: { $0.shows.asset == picture }) ?? 0) + sections.values.reduce(0) { sum, section in sum + section.blocks.reduce(0) { $0 + $1.inlines.count(of: picture) } }
    }

    /// Takes a picture out of the text wherever it is, with its caption, and off the pinboard. Passages the author decided
    /// about move along, as when the picture is deleted by hand.
    public mutating func removePicture(_ picture: AssetName, ids: inout IdentityMaker) throws {
        let pins = board?.pins.filter { $0.shows.asset == picture } ?? []
        if !pins.isEmpty { try removePins(Set(pins.map(\.id))) }
        for id in sections.keys.sorted(by: { $0.description < $1.description }) {
            guard let section = sections[id], section.assets.contains(picture) else { continue }
            // What is inside a footnote or a caption has no position on the page.
            let opening = section.opening.map { $0.withoutInner(picture) }
            let scenes = section.scenes.map { ProjectScene(header: $0.header, blocks: $0.blocks.map { $0.withoutInner(picture) }) }
            try edit(id) { section in
                section.setContent(opening: opening, scenes: scenes)
                return nil
            }
            var position = 0, places: [Int] = []
            for block in section.blocks {
                var offset = position
                for inline in block.inlines {
                    if case .picture(let shown) = inline, shown.asset == picture { places.append(offset) }
                    offset += inline.length
                }
                position += block.length + 1
            }
            for place in places.reversed() { _ = try cut(place..<(place + 1), in: id, ids: &ids) }
        }
    }
}

extension ProjectSection {
    /// The files of the pictures in its text.
    public var assets: Set<AssetName> {
        blocks.reduce(into: []) { $1.inlines.collectAssets(into: &$0) }
    }
}

extension TextBlock {
    fileprivate func withoutInner(_ picture: AssetName) -> TextBlock {
        let changed = inlines.map { $0.withoutInner(picture) }
        return changed == inlines ? self : TextBlock(header: header, inlines: changed)
    }

    fileprivate func without(_ picture: AssetName) -> TextBlock {
        guard inlines.count(of: picture) > 0 else { return self }
        return TextBlock(header: header, inlines: inlines.filter {
            if case .picture(let shown) = $0 { shown.asset != picture } else { true }
        }.map { $0.withoutInner(picture) })
    }
}

extension Inline {
    fileprivate func withoutInner(_ picture: AssetName) -> Inline {
        switch self {
        case .text, .unknown: return self
        case .footnote(let note):
            return .footnote(Footnote(id: note.id, content: note.content.map { $0.without(picture) }, extras: note.extras))
        case .picture(var shown):
            shown.caption = shown.caption.map { $0.without(picture) }
            return .picture(shown)
        }
    }
}

extension [Inline] {
    fileprivate func count(of picture: AssetName) -> Int {
        reduce(0) { sum, inline in
            switch inline {
            case .text, .unknown: sum
            case .footnote(let note): sum + note.content.reduce(0) { $0 + $1.inlines.count(of: picture) }
            case .picture(let shown):
                sum + (shown.asset == picture ? 1 : 0) + shown.caption.reduce(0) { $0 + $1.inlines.count(of: picture) }
            }
        }
    }
}

/// Reading a whole book takes longer than a letter may. Whatever does it says so here, so that a test can count how often
/// that happens, on a Mac of any speed.
package enum WholeBook {
    @TaskLocal package static var onRead: (@Sendable () -> Void)?
}

extension ProjectHistory {
    /// Every picture that undoing or redoing could show again. A step shares most chapters with the one before it, and
    /// those are not looked at again.
    public var pictures: Set<AssetName> {
        var found: Set<AssetName> = [], earlier: [SectionID: ProjectSection] = [:]
        for step in past + future {
            if let board = step.project.board { found.formUnion(board.assets) }
            for (id, section) in step.project.sections where earlier[id] != section {
                found.formUnion(section.assets)
                earlier[id] = section
            }
        }
        return found
    }
}
