import Foundation

// What is different while writing a screenplay, a play or a page of script in a book. Which key leads where is a table in
// `Form.swift`. Here is what follows from it for the lines around: a line belongs to the name above it, and in a project
// that is a script scenes begin at their headings.

extension Project {
    // MARK: The kind of project

    /// What the rules make of it, whatever it was before (`setForm`).
    ///
    /// The usual section of the old form becomes the usual one of the new, unless the new form has that kind as well: a
    /// chapter becomes a script and comes back as a chapter. What a screenplay calls action is a stage direction in a play,
    /// and the other way. An empty page waits for what the new form begins with.
    mutating func turn(into new: FormID, ids: inout IdentityMaker) throws {
        let old = ProjectForm.named(form), rules = ProjectForm.named(new)
        form = new
        for id in outline.sections(in: .body) + outline.sections(in: .unplaced) {
            guard let section = sections[id] else { continue }
            let isEmpty = section.length <= 1
            if let was = old.bodyRoles.first, let usual = rules.bodyRoles.first, section.header.role == was,
               isEmpty && section.title.isEmpty || !rules.bodyRoles.contains(was) {
                try updateSection(id) { $0.role = usual }
            }
            // Only a script has anything else than ordinary text to begin with, and only where scenes are written.
            let kinds = [old, rules].map { $0.isScript ? $0.usualElement : ProjectForm.TextElement(.paragraph, next: .paragraph) }
            if isEmpty, !section.scenes.isEmpty, section.blocks.first?.kind == kinds[0].kind {
                try setElement(kinds[1], 0..<0, in: id, ids: &ids)
            }
            // A book can have a page of either in it.
            if rules.isScript {
                let other: BlockKind = rules.telling == .action ? .stageDirection : .action
                try turnLines(in: id) { $0.kind == other ? rules.telling : nil }
            }
            try beginScenes(in: id, ids: &ids)
        }
    }

    /// - Parameter kind: what a line becomes, or nil if it stays.
    mutating func turnLines(in id: SectionID, _ kind: (TextBlock) -> BlockKind?) throws {
        guard let section = sections[id], section.blocks.contains(where: { kind($0) != nil }) else { return }
        func turned(_ blocks: [TextBlock]) -> [TextBlock] {
            blocks.map { block in
                guard let new = kind(block) else { return block }
                var header = block.header
                header.kind = new
                return TextBlock(header: header, inlines: block.inlines)
            }
        }
        try setSection(ProjectSection(
            header: section.header, opening: turned(section.opening),
            scenes: section.scenes.map { ProjectScene(header: $0.header, blocks: turned($0.blocks)) }
        ))
    }

    /// Whether there is nothing on any page yet, so that nobody has decided what this becomes.
    public var hasNoWords: Bool { sections.count <= 1 && sections.values.allSatisfy { $0.length <= 1 } }

    // MARK: Keys

    /// The line a position is in, if it has no words.
    func emptyLine(at position: Int, in id: SectionID) -> TextBlock? {
        guard let line = sections[id]?.line(at: position), line.block.length == 0 else { return nil }
        return line.block
    }

    /// The Tab key, in a line of a script that is still empty, wherever that script is.
    /// - Returns: false if Tab means nothing else here than anywhere.
    public mutating func turnLine(at position: Int, in id: SectionID, ids: inout IdentityMaker) throws -> Bool {
        guard let kind = kindByTab(at: position, in: id), let element = ProjectForm.named(form).element(kind) else { return false }
        try setElement(element, position..<position, in: id, ids: &ids)
        return true
    }

    /// What Tab makes of the line at a position, or nil where it is an ordinary Tab.
    public func kindByTab(at position: Int, in id: SectionID) -> BlockKind? {
        let rules = ProjectForm.named(form)
        guard let block = emptyLine(at: position, in: id) else { return nil }
        return rules.element(block.kind)?.tabbed
    }

    /// The sign that was finished right before a position, if one was, such as "int." at the start of a line.
    public func sign(before position: Int, in id: SectionID) -> ProjectForm.Sign? {
        let rules = ProjectForm.named(form)
        guard !rules.signs.isEmpty, let (block, start) = sections[id]?.line(at: position) else { return nil }
        let typed = String(decoding: block.plainText.utf16.prefix(position - start), as: UTF16.self).lowercased()
        return rules.signs.first { sign in
            sign.kinds.contains(block.kind) && sign.words.contains(typed)
                // In front of words that are there already, a bracket is only a bracket.
                && (!sign.isTakenOut || block.length == position - start)
        }
    }

    /// Makes the line what a sign says.
    /// - Returns: where the caret goes.
    public mutating func follow(_ sign: ProjectForm.Sign, before position: Int, in id: SectionID, ids: inout IdentityMaker) throws -> Int {
        guard let element = ProjectForm.named(form).element(sign.becomes), let start = sections[id]?.line(at: position)?.start else { return position }
        if sign.isTakenOut { try type("", replacing: start..<position, in: id, ids: &ids) }
        try setElement(element, start..<start, in: id, ids: &ids)
        return sign.isTakenOut ? start : position
    }

    /// Whether a bracket typed here is the one the page already shows at the end of an aside.
    public func isClosingShown(_ text: String, at range: Range<Int>, in id: SectionID) -> Bool {
        guard range.isEmpty, text == ")" || text == "）", let (block, start) = sections[id]?.line(at: range.lowerBound),
              range.lowerBound == start + block.length else { return false }
        return ProjectForm.named(form).brackets(around: block) != nil && !ProjectForm.hasOpenBracket(block.plainText)
    }

    // MARK: Scenes

    /// Begins a new scene at a position. In a script it begins with its heading, which is still empty.
    /// - Returns: where the caret goes.
    public mutating func beginScene(at position: Int, in id: SectionID, ids: inout IdentityMaker) throws -> Int {
        let rules = ProjectForm.named(form)
        guard rules.isScript, let heading = rules.element(.sceneHeading), let (block, start) = sections[id]?.line(at: position) else {
            let scene = try splitScene(at: position, in: id, ids: &ids)
            guard let first = sections[id]?.scenes.first(where: { $0.id == scene })?.blocks.first else { return position }
            return sections[id]?.position(of: first.id) ?? position
        }
        let offset = position - start
        var caret = position
        if block.length > 0 {
            let isInside = offset > 0 && offset < block.length
            // Not `type`: that one looks after scenes too, and the empty line isn't a heading yet.
            try edit(id) { $0.type(isInside ? "\n\n" : "\n", replacing: position..<position, ids: &ids) }
            if offset > 0 { caret += 1 }
        }
        try setElement(heading, caret..<caret, in: id, ids: &ids)
        return caret
    }

    /// In a script every scene heading begins a scene. In a book none does, because a page of script stays inside its chapter.
    mutating func beginScenes(in id: SectionID, ids: inout IdentityMaker) throws {
        guard ProjectForm.named(form).isScript else { return }
        // The first and last pages of a book have no scenes.
        if let zone = outline.zone(of: id), zone == .front || zone == .back { return }
        while let position = sections[id]?.headingInsideScene {
            try splitScene(at: position, in: id, ids: &ids)
        }
    }

    // MARK: Lines and names

    /// After lines were made something else: what is said stands under a name, and what isn't said doesn't.
    mutating func linesFollow(
        from before: ProjectSection, _ range: Range<Int>, in id: SectionID, _ rules: ProjectForm, ids: inout IdentityMaker
    ) throws {
        let old = before.blocks, reached = Set(before.blocks(touching: range).map(\.block.id)), touched = old.indices.filter { reached.contains(old[$0].id) }
        guard let first = touched.first, let last = touched.last, let new = sections[id]?.blocks, new.count == old.count else { return }
        let scenes = before.sceneStartBlocks
        var changes: [(BlockID, BlockKind)] = []
        let spoken: Set<BlockKind> = [.dialogue, .parenthetical]
        // The text of a book below a page of script is nobody's line.
        let told: Set<BlockKind> = rules.isScript ? [rules.telling, .paragraph] : [.action, .stageDirection]
        if first == last, old[first].length > 0, new[first].kind == .cue, old[first].kind != .cue, first + 1 < old.count {
            let below = old[first + 1]
            if told.contains(below.kind), below.length > 0, !scenes.contains(below.id) { changes.append((below.id, .dialogue)) }
        }
        if old[last].kind == .cue, !([.cue] + spoken).contains(new[last].kind) {
            for block in old[(last + 1)...] {
                guard spoken.contains(block.kind), !scenes.contains(block.id) else { break }
                changes.append((block.id, rules.telling))
            }
        }
        for (block, kind) in changes { try updateBlock(block, in: id) { $0.kind = kind } }
        guard rules.isScript else { return }
        // A heading that is none any more was the only reason for a scene here, unless the author has said something about it.
        for index in touched where old[index].kind == .sceneHeading && new[index].kind != .sceneHeading {
            guard let scene = sections[id]?.scenes.first(where: { $0.blocks.first?.id == old[index].id }), scene.header.isPlain,
                  sections[id]?.blocks.first?.id != old[index].id else { continue }
            try joinSceneToPrevious(scene.id)
        }
        try beginScenes(in: id, ids: &ids)
    }
}

extension ProjectSection {
    /// The paragraph a caret is in, and where that begins. Asked at every key, so nothing is copied for it.
    func line(at position: Int) -> (block: TextBlock, start: Int)? {
        var start = 0
        func find(_ blocks: [TextBlock]) -> TextBlock? {
            for block in blocks {
                let end = start + block.length
                if position <= end { return block }
                start = end + 1
            }
            return nil
        }
        if let block = find(opening) { return (block, start) }
        for scene in scenes { if let block = find(scene.blocks) { return (block, start) } }
        return nil
    }

    /// The first scene heading with something of its scene above it.
    var headingInsideScene: Int? {
        var position = 0
        func inside(_ blocks: [TextBlock], isOpening: Bool) -> Int? {
            var hasMore = isOpening
            for block in blocks {
                if block.kind == .sceneHeading {
                    if hasMore { return position }
                    hasMore = true
                }
                if block.length > 0 { hasMore = true }
                position += block.length + 1
            }
            return nil
        }
        if let found = inside(opening, isOpening: true) { return found }
        for scene in scenes { if let found = inside(scene.blocks, isOpening: false) { return found } }
        return nil
    }

    var sceneStartBlocks: Set<BlockID> { Set(scenes.compactMap(\.blocks.first?.id)) }

    /// Deleting empty lines above a scene heading takes the lines and not the scene. The same letters are gone either way,
    /// but the break that goes is the one before them.
    func leavingHeading(_ range: Range<Int>) -> Range<Int> {
        guard !range.isEmpty, range.lowerBound > 0 else { return range }
        var position = 0, startsLine = false
        for scene in [opening] + scenes.map(\.blocks) {
            for (index, block) in scene.enumerated() {
                if position == range.lowerBound, index > 0 { startsLine = true }
                if position == range.upperBound { return startsLine && index == 0 && block.kind == .sceneHeading ? range.lowerBound - 1..<range.upperBound - 1 : range }
                position += block.length + 1
            }
        }
        return range
    }
}

extension SceneHeader {
    /// Nobody has given it anything.
    var isPlain: Bool { self == SceneHeader(record: SceneRecord(id: id)) }
}
