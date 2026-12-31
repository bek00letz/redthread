import Foundation

// Every change to the text of a section. Positions are UTF-16 offsets into the section as one text,
// where each paragraph is followed by one break: the same positions AppKit uses for the rendered text.
//
// One rule decides every identity: it stays with the first piece that still has content.

public enum EditError: Error, Equatable, Sendable {
    case noSuchScene
    case noSuchSection
    case noSuchItem
    case noSuchKind
    case noSuchLabel
    case noSuchNote
    case noSuchPin
    case noSuchThread
    /// A pin can't belong to somebody, or to a place or scene, that isn't in the project.
    case noSuchOwner
    case nothingBefore
    case differentWorlds
    case wouldContainItself
    case replacementNeeded
    case identityInUse
    /// The words are no longer the ones the change was made for.
    case textChanged
}

/// What an edit inside one section has to know about the project around it.
package struct EditContext: Sendable {
    /// Identities used in the rest of the project.
    package var elsewhere: Set<UUID> = []
    /// False when the text comes from another project.
    package var trusted = true
    /// The project's language, for sections that do not set their own.
    package var language: LanguageTag?

    package init(elsewhere: Set<UUID> = [], trusted: Bool = true, language: LanguageTag? = nil) {
        self.elsewhere = elsewhere
        self.trusted = trusted
        self.language = language
    }
}

extension ProjectSection {
    /// A run of blocks under one scene, or the section's opening when there is no header.
    private struct Group {
        var header: SceneHeader?
        var blocks: [TextBlock]
    }

    /// Where a paragraph's identity and kind come from after an edit.
    private enum Origin {
        case first
        case last
        case new(BlockHeader)
        case pasted(BlockHeader, whole: Bool)
    }

    private struct Place {
        var group: Int
        var index: Int
        var offset: Int
    }

    private var groups: [Group] {
        [Group(header: nil, blocks: opening)] + scenes.map { Group(header: $0.header, blocks: $0.blocks) }
    }

    private mutating func setGroups(_ groups: [Group]) {
        self = ProjectSection(
            header: header,
            opening: groups[0].blocks,
            scenes: groups.dropFirst().compactMap { group in
                group.header.map { ProjectScene(header: $0, blocks: group.blocks) }
            }
        )
    }

    /// Finds the paragraph a position falls in, moving it off the middle of a character.
    private static func locate(_ position: Int, in groups: [Group]) -> Place {
        var remaining = max(0, position)
        var last = Place(group: 0, index: 0, offset: 0)
        for (groupIndex, group) in groups.enumerated() {
            for (index, block) in group.blocks.enumerated() {
                let length = block.length
                if remaining <= length {
                    return Place(group: groupIndex, index: index, offset: block.aligned(remaining))
                }
                remaining -= length + 1
                last = Place(group: groupIndex, index: index, offset: length)
            }
        }
        return last
    }

    /// The position where a block begins, or nil if it is not in this section.
    public func position(of block: BlockID) -> Int? {
        var position = 0
        for candidate in blocks {
            if candidate.id == block { return position }
            position += candidate.length + 1
        }
        return nil
    }

    /// The block at a position and the position inside it.
    public func location(at position: Int) -> (block: BlockID, offset: Int) {
        let groups = self.groups
        let place = Self.locate(position, in: groups)
        return (groups[place.group].blocks[place.index].id, place.offset)
    }

    // MARK: Replacing text

    /// The one operation behind typing, deleting, pasting and find and replace.
    ///
    /// - A range that crosses a scene break removes the break. The joined scene's title and note are kept
    ///   on the scene that remains, unless the scene is in `leaving` because it is on the clipboard.
    /// - Text that lands in a paragraph of another language is marked with its own.
    @discardableResult
    package mutating func replace(
        _ range: Range<Int>, with fragment: Fragment, leaving: Set<SceneID> = [],
        in context: EditContext = EditContext(), ids: inout IdentityMaker
    ) -> EditMap {
        let sectionLanguage = header.language ?? context.language
        let old = groups
        let low = Self.locate(range.lowerBound, in: old)
        let high = Self.locate(range.upperBound, in: old)
        let firstBlock = old[low.group].blocks[low.index]
        let lastBlock = old[high.group].blocks[high.index]
        let isSameBlock = low.group == high.group && low.index == high.index
        let crossesScenes = low.group != high.group
        let head = firstBlock.slice(0..<low.offset)
        let tail = lastBlock.slice(high.offset..<lastBlock.length)
        let before = Array(old[low.group].blocks[..<low.index])
        let after = Array(old[high.group].blocks[(high.index + 1)...])
        let lines = fragment.lines
        let insertsNothing = lines.count == 1 && lines[0].inlines.isEmpty

        // Which scene the joined text belongs to when nothing new starts a scene.
        let lastSceneSurvives = crossesScenes && insertsNothing && head.isEmpty && before.isEmpty
            && !(tail.isEmpty && after.isEmpty)
        let lastLineStartsScene: Bool = {
            guard crossesScenes, let start = lines.last(where: { $0.start != nil })?.start else { return false }
            return start == .partial
        }()

        // 1. Decide which paragraph keeps which identity.
        var firstKept = false, lastKept = false
        var origins: [Origin] = []
        if lines.count == 1 {
            let lastBlockSurvives = !isSameBlock && head.isEmpty && insertsNothing && !tail.isEmpty
            origins = [lastBlockSurvives ? .last : .first]
        } else {
            let tailKeepsFirst = isSameBlock && head.isEmpty && !tail.isEmpty
            if head.isEmpty, let header = lines[0].header {
                origins.append(.pasted(header, whole: lines[0].isWhole))
            } else {
                origins.append(tailKeepsFirst ? .new(firstBlock.header) : .first)
            }
            for line in lines.dropFirst().dropLast() {
                if let header = line.header {
                    origins.append(.pasted(header, whole: line.isWhole))
                } else {
                    origins.append(.new(firstBlock.header))
                }
            }
            let line = lines[lines.count - 1]
            if tail.isEmpty, !line.inlines.isEmpty, let header = line.header {
                origins.append(.pasted(header, whole: line.isWhole))
            } else if isSameBlock, case .first = origins[0] {
                origins.append(.new(firstBlock.header))
            } else {
                origins.append(.last)
            }
        }
        for origin in origins {
            if case .first = origin { firstKept = true }
            if case .last = origin { lastKept = true }
        }

        // 2. Collect what is already in use, so a pasted identity is only kept if it is free.
        var claims = IdentityClaims(used: [], trusted: context.trusted)
        if fragment.bringsIdentities {
            var used: [UUID] = [id.uuid]
            used += header.absorbedScenes.map(\.id.uuid) + header.absorbedSections.map(\.id.uuid)
            for (index, group) in old.enumerated() {
                if let header = group.header, !leaving.contains(header.id) {
                    used += header.allRecords.map(\.id.uuid)
                }
                if index < low.group || index > high.group {
                    for block in group.blocks { block.collectIdentities(into: &used) }
                }
            }
            for block in before + after { block.collectIdentities(into: &used) }
            for inline in head + tail { inline.collectIdentities(into: &used) }
            if firstKept { used.append(firstBlock.id.uuid) }
            if lastKept { used.append(lastBlock.id.uuid) }
            claims.used = context.elsewhere.union(used)
        }

        // 3. Build the new paragraphs.
        var built: [TextBlock] = []
        for (index, line) in lines.enumerated() {
            var blockHeader: BlockHeader
            var isPasted = false
            switch origins[index] {
            case .first: blockHeader = firstBlock.header
            case .last: blockHeader = lastBlock.header
            case .new(let template): blockHeader = template.with(id: ids.make())
            case .pasted(let template, let whole):
                blockHeader = template.with(id: whole ? claims.keepOrReplace(template.id, &ids) : ids.make())
                isPasted = true
            }
            var inlines = line.inlines.map { $0.claimed(&claims, &ids) }
            if let source = fragment.language {
                if isPasted, blockHeader.language == nil, source != sectionLanguage { blockHeader.language = source }
                let own = line.header?.language ?? source
                if own != blockHeader.language ?? sectionLanguage { inlines = inlines.map { $0.speaking(own) } }
            }
            if index == 0 { inlines = head + inlines }
            if index == lines.count - 1 {
                let own = lastBlock.header.language ?? sectionLanguage
                let differs = own != blockHeader.language ?? sectionLanguage
                inlines += differs ? tail.map { inline in own.map(inline.speaking) ?? inline } : tail
            }
            built.append(TextBlock(header: blockHeader, inlines: inlines))
        }

        // 4. Put them back into scenes.
        var result = Array(old[..<low.group])
        var joined = crossesScenes ? old[(low.group + 1)...high.group].compactMap(\.header) : []
        var current = Group(header: old[low.group].header, blocks: before)
        var reserved: SceneHeader?
        if lastSceneSurvives {
            let survivor = joined.removeLast()
            if let first = current.header {
                joined.insert(first, at: 0)
            } else {
                result.append(Group(header: nil, blocks: []))
            }
            current = Group(header: survivor, blocks: [])
        } else if lastLineStartsScene {
            reserved = joined.removeLast()
        }
        joined.removeAll { leaving.contains($0.id) }
        if current.header != nil {
            current.header?.absorb(joined)
        } else {
            header.absorbedScenes += joined.flatMap(\.allRecords)
        }
        let lastStart = lines.lastIndex { $0.start != nil }
        for (index, block) in built.enumerated() {
            if let start = lines[index].start {
                result.append(current)
                if index == lastStart, let scene = reserved {
                    current = Group(header: scene, blocks: [])
                } else {
                    current = Group(header: Self.newScene(start, &claims, &ids), blocks: [])
                }
            }
            current.blocks.append(block)
        }
        current.blocks += after
        result.append(current)
        result += old[(high.group + 1)...]
        setGroups(result)

        let tailOffset = (lines.count == 1 ? head.reduce(0) { $0 + $1.length } : 0)
            + lines[lines.count - 1].inlines.reduce(0) { $0 + $1.length }
        var removed: Set<BlockID> = []
        var isInside = false
        outer: for (groupIndex, group) in old.enumerated() {
            for (index, block) in group.blocks.enumerated() {
                if groupIndex == high.group, index == high.index { break outer }
                if isInside { removed.insert(block.id) }
                if groupIndex == low.group, index == low.index { isInside = true }
            }
        }
        return EditMap(
            start: .init(block: firstBlock.id, offset: low.offset),
            end: .init(block: lastBlock.id, offset: high.offset),
            removed: removed,
            newStart: .init(block: built[0].id, offset: low.offset),
            newStartLength: built[0].length,
            newEnd: .init(block: built[built.count - 1].id, offset: tailOffset)
        )
    }

    private static func newScene(
        _ start: Fragment.SceneStart, _ claims: inout IdentityClaims, _ ids: inout IdentityMaker
    ) -> SceneHeader {
        guard case .whole(let header) = start else {
            return SceneHeader(record: SceneRecord(id: ids.make()))
        }
        return header.claimed(&claims, &ids)
    }

    /// Text typed at the keyboard. It continues the marks of the character before it.
    @discardableResult
    package mutating func type(
        _ text: String, replacing range: Range<Int>, in context: EditContext = EditContext(),
        ids: inout IdentityMaker
    ) -> EditMap {
        let groups = self.groups
        let place = Self.locate(range.lowerBound, in: groups)
        let marks = groups[place.group].blocks[place.index].marks(before: place.offset)
        return replace(range, with: Fragment(plain: text, marks: marks), in: context, ids: &ids)
    }

    /// Return at the end of a heading or cue moves on to what normally follows it, as the form says.
    /// So does Return in one that is still empty, and in a script also Return inside one: the rest is no second name.
    @discardableResult
    package mutating func splitBlock(at position: Int, form: ProjectForm, ids: inout IdentityMaker) -> EditMap {
        let wasEmpty = block(location(at: position).block)?.length == 0
        let map = replace(position..<position, with: .paragraphBreak, ids: &ids)
        if map.start.offset > 0 || wasEmpty, let new = block(map.newEnd.block), new.length == 0 || form.isOneLine(new.kind),
           let next = form.kind(after: new.kind) {
            updateBlock(new.id) { header in
                header.kind = next
                header.level = nil
            }
        }
        return map
    }

    public func block(_ id: BlockID) -> TextBlock? {
        opening.first { $0.id == id } ?? scenes.lazy.flatMap(\.blocks).first { $0.id == id }
    }

    // MARK: Copying

    /// Takes a copy of a range. Scene breaks inside it come along; a scene only counts as whole
    /// when all of it was taken.
    package func copy(
        _ range: Range<Int>, origin: ProjectID? = nil, language: LanguageTag? = nil
    ) -> Fragment {
        let groups = self.groups
        let low = Self.locate(range.lowerBound, in: groups)
        let high = Self.locate(range.upperBound, in: groups)
        var lines: [Fragment.Line] = []
        for groupIndex in low.group...high.group {
            let blocks = groups[groupIndex].blocks
            let from = groupIndex == low.group ? low.index : 0
            let to = groupIndex == high.group ? high.index : blocks.count - 1
            guard from <= to else { continue }
            for index in from...to {
                let block = blocks[index]
                let isFirst = groupIndex == low.group && index == low.index
                let isLast = groupIndex == high.group && index == high.index
                let start = isFirst ? low.offset : 0
                let end = isLast ? high.offset : block.length
                let inlines = block.slice(start..<max(start, end))
                var sceneStart: Fragment.SceneStart?
                if groupIndex > low.group, index == 0, !(isLast && inlines.isEmpty), let header = groups[groupIndex].header {
                    let isWhole = groupIndex < high.group
                        || (high.index == blocks.count - 1 && high.offset == blocks[high.index].length)
                    sceneStart = isWhole ? .whole(header) : .partial
                }
                lines.append(Fragment.Line(
                    header: isLast && inlines.isEmpty ? nil : block.header,
                    isWhole: start == 0 && end == block.length,
                    start: sceneStart, inlines: inlines
                ))
            }
        }
        return Fragment(origin: origin, language: header.language ?? language, lines: lines)
    }

    /// Takes a range out, to be put back somewhere else.
    ///
    /// Whole paragraphs and scenes leave with their identities, so pasting them moves them and
    /// decisions about them follow. What stays behind never holds an identity that left.
    package mutating func cut(
        _ range: Range<Int>, origin: ProjectID? = nil, in context: EditContext = EditContext(),
        ids: inout IdentityMaker
    ) -> (fragment: Fragment, map: EditMap) {
        let fragment = copy(range, origin: origin, language: context.language)
        var map = replace(range, with: .nothing, leaving: fragment.wholeScenes, in: context, ids: &ids)
        let taken = Set(fragment.lines.compactMap { line -> BlockID? in
            line.isWhole && !line.inlines.isEmpty ? line.header?.id : nil
        })
        if taken.contains(map.newStart.block), block(map.newStart.block)?.length == 0 {
            var groups = self.groups
            for groupIndex in groups.indices {
                for index in groups[groupIndex].blocks.indices
                where groups[groupIndex].blocks[index].id == map.newStart.block {
                    groups[groupIndex].blocks[index].header.id = ids.make()
                    map.newStart.block = groups[groupIndex].blocks[index].id
                    map.newEnd.block = map.newStart.block
                    setGroups(groups)
                    map.leaving = taken
                    return (fragment, map)
                }
            }
        }
        map.leaving = taken
        return (fragment, map)
    }

    // MARK: Marks and kinds

    /// Changes the marks of the text in a range. Footnotes and pictures inside it are left alone.
    package mutating func mark(_ range: Range<Int>, _ change: (inout Marks) -> Void) {
        var groups = self.groups
        let low = Self.locate(range.lowerBound, in: groups)
        let high = Self.locate(range.upperBound, in: groups)
        for groupIndex in low.group...high.group {
            for index in groups[groupIndex].blocks.indices {
                if groupIndex == low.group, index < low.index { continue }
                if groupIndex == high.group, index > high.index { continue }
                let block = groups[groupIndex].blocks[index]
                let start = groupIndex == low.group && index == low.index ? low.offset : 0
                let end = groupIndex == high.group && index == high.index ? high.offset : block.length
                guard start < end else { continue }
                let middle = block.slice(start..<end).map { inline -> Inline in
                    guard case .text(let text, var marks) = inline else { return inline }
                    change(&marks)
                    return .text(text, marks)
                }
                groups[groupIndex].blocks[index].setInlines(
                    block.slice(0..<start) + middle + block.slice(end..<block.length)
                )
            }
        }
        setGroups(groups)
    }

    /// Changes a paragraph's kind, level or language. Its identity cannot change.
    @discardableResult
    package mutating func updateBlock(_ id: BlockID, _ change: (inout BlockHeader) -> Void) -> Bool {
        var groups = self.groups
        for groupIndex in groups.indices {
            if let index = groups[groupIndex].blocks.firstIndex(where: { $0.id == id }) {
                change(&groups[groupIndex].blocks[index].header)
                groups[groupIndex].blocks[index].header.id = id
                setGroups(groups)
                return true
            }
        }
        return false
    }

    /// The paragraphs a range touches, each with the part of the range inside it. A caret touches the paragraph
    /// it is in. A selection that ends where a paragraph begins does not touch that one.
    public func blocks(touching range: Range<Int>) -> [(block: TextBlock, part: Range<Int>)] {
        var found: [(block: TextBlock, part: Range<Int>)] = []
        var start = 0
        for block in blocks {
            let end = start + block.length
            if start > range.lowerBound, start >= range.upperBound { break }
            if end >= range.lowerBound {
                found.append((block, max(start, range.lowerBound)..<max(start, range.lowerBound, min(end, range.upperBound))))
            }
            start = end + 1
        }
        return found
    }

    /// Changes every paragraph a range touches. Identities cannot change.
    package mutating func updateBlocks(touching range: Range<Int>, _ change: (inout BlockHeader) -> Void) {
        let touched = Set(blocks(touching: range).map(\.block.id))
        var groups = self.groups
        for groupIndex in groups.indices {
            for index in groups[groupIndex].blocks.indices where touched.contains(groups[groupIndex].blocks[index].id) {
                let id = groups[groupIndex].blocks[index].id
                change(&groups[groupIndex].blocks[index].header)
                groups[groupIndex].blocks[index].header.id = id
            }
        }
        setGroups(groups)
    }

    // MARK: Scenes

    package struct SceneSplit {
        /// The scene that did not exist before.
        package var new: SceneID
        /// The scene that begins at the break. Usually the new one.
        package var afterBreak: SceneID
        package var map: EditMap?
    }

    /// Puts a scene break at a position, splitting the paragraph if needed.
    /// The scene's identity, title and note stay with the first part that has text.
    @discardableResult
    package mutating func splitScene(at position: Int, ids: inout IdentityMaker) -> SceneSplit {
        var groups = self.groups
        var place = Self.locate(position, in: groups)
        var map: EditMap?
        let block = groups[place.group].blocks[place.index]
        if place.offset > 0 {
            if place.offset == block.length, place.index + 1 < groups[place.group].blocks.count {
                place.index += 1
            } else {
                map = replace(position..<position, with: .paragraphBreak, ids: &ids)
                groups = self.groups
                place.index += 1
            }
        }
        let group = groups[place.group]
        let first = Array(group.blocks[..<place.index]), second = Array(group.blocks[place.index...])
        let fresh = SceneHeader(record: SceneRecord(id: ids.make()))
        var after = fresh.id
        if group.header == nil {
            groups[place.group].blocks = first
            groups.insert(Group(header: fresh, blocks: second), at: place.group + 1)
        } else {
            let secondKeeps = first.allSatisfy { $0.length == 0 } && second.contains { $0.length > 0 }
            let firstBlocks = first.isEmpty ? [TextBlock(id: ids.make())] : first
            if secondKeeps, let kept = group.header { after = kept.id }
            groups[place.group] = Group(header: secondKeeps ? fresh : group.header, blocks: firstBlocks)
            groups.insert(Group(header: secondKeeps ? group.header : fresh, blocks: second), at: place.group + 1)
        }
        setGroups(groups)
        return SceneSplit(new: fresh.id, afterBreak: after, map: map)
    }

    /// Removes the break above a scene. The scene before keeps its identity and also keeps
    /// the joined scene's title and note.
    package mutating func joinSceneToPrevious(_ id: SceneID) throws {
        var groups = self.groups
        guard let index = groups.firstIndex(where: { $0.header?.id == id }), let header = groups[index].header else {
            throw EditError.noSuchScene
        }
        let joined = groups.remove(at: index)
        groups[index - 1].blocks += joined.blocks
        if groups[index - 1].header != nil {
            groups[index - 1].header?.absorb([header])
        } else {
            self.header.absorbedScenes += header.allRecords
        }
        setGroups(groups)
    }

    package mutating func removeScene(_ id: SceneID, ids: inout IdentityMaker) -> ProjectScene? {
        guard let index = scenes.firstIndex(where: { $0.id == id }) else { return nil }
        var remaining = scenes
        let scene = remaining.remove(at: index)
        let isEmptied = remaining.isEmpty && opening.isEmpty
        self = ProjectSection(
            header: header, opening: isEmptied ? [TextBlock(id: ids.make())] : opening, scenes: remaining
        )
        return scene
    }

    package mutating func insertScene(_ scene: ProjectScene, at index: Int) {
        var all = scenes
        all.insert(scene, at: min(max(index, 0), all.count))
        // A section that was only an empty paragraph has nothing to say before its first scene.
        let isBlank = scenes.isEmpty && opening.count == 1 && opening[0].length == 0
        self = ProjectSection(header: header, opening: isBlank ? [] : opening, scenes: all)
    }

    /// Replaces the text with what was read back from a view.
    package mutating func setContent(opening: [TextBlock], scenes: [ProjectScene]) {
        self = ProjectSection(header: header, opening: opening, scenes: scenes)
    }

    /// Keeps identities that are free and replaces the rest. A scene's joined records are not copied,
    /// because old links must keep leading to the original.
    package func claimed(_ claims: inout IdentityClaims, _ ids: inout IdentityMaker) -> ProjectSection {
        var newHeader = header
        newHeader.id = claims.keepOrReplace(id, &ids)
        newHeader.absorbedScenes = header.absorbedScenes.filter { claims.claimIfFree($0.id.uuid) }
        newHeader.absorbedSections = header.absorbedSections.filter { claims.claimIfFree($0.id.uuid) }
        return ProjectSection(
            header: newHeader,
            opening: opening.map { $0.claimed(&claims, &ids) },
            scenes: scenes.map { $0.claimed(&claims, &ids) }
        )
    }
}

extension ProjectScene {
    package func speaking(_ language: LanguageTag) -> ProjectScene {
        ProjectScene(header: header, blocks: blocks.map { $0.speaking(language) })
    }

    package func claimed(_ claims: inout IdentityClaims, _ ids: inout IdentityMaker) -> ProjectScene {
        ProjectScene(header: header.claimed(&claims, &ids), blocks: blocks.map { $0.claimed(&claims, &ids) })
    }
}

extension SceneHeader {
    package func claimed(_ claims: inout IdentityClaims, _ ids: inout IdentityMaker) -> SceneHeader {
        var copy = self
        copy.record.id = claims.keepOrReplace(id, &ids)
        copy.absorbed = absorbed.filter { claims.claimIfFree($0.id.uuid) }
        return copy
    }
}

extension IdentityClaims {
    package mutating func claimIfFree(_ uuid: UUID) -> Bool {
        trusted && used.insert(uuid).inserted
    }
}
