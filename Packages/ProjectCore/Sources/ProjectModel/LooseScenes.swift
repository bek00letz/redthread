import Foundation

/// A scene can stand outside every chapter, under Not placed. The outline holds sections, so such a scene has a
/// section around it that is only its holder. The author sees one thing, the scene, so whatever they say about the
/// row belongs to the scene, whichever of the two the file keeps it on.
extension ProjectSection {
    /// The scene of a section that is only its holder, with everything that was said about the holder.
    ///
    /// Nil if the section holds something a scene has no room for, or that would replace other words of the author.
    /// Then it is a section in its own right.
    public var looseScene: ProjectScene? {
        guard header.role == .loose, scenes.count == 1, opening.allSatisfy({ $0.length == 0 }),
              // Not understood here, so it stays where it is.
              header.extras.isEmpty,
              let title = Self.one(of: header.title, scenes[0].title), let note = Self.one(of: header.note, scenes[0].note)
        else { return nil }
        var scene = scenes[0]
        scene.header.record.title = title
        scene.header.record.note = note
        // The one that shows is the holder's. A list may hold several.
        scene.header.record.labels = header.labels + scene.header.record.labels.filter { !header.labels.contains($0) }
        scene.header.record.wordTarget = header.wordTarget ?? scene.header.record.wordTarget
        scene.header.absorbed += header.absorbedScenes
        return scene
    }

    private static func one(of first: ExactString, _ second: ExactString) -> ExactString? {
        first.isEmpty || first == second ? second : second.isEmpty ? first : nil
    }
}

extension Project {
    /// Takes a scene out of its section and lets it stand alone, in a holder of its own.
    /// - Returns: the holder.
    @discardableResult
    public mutating func setAside(
        _ id: SceneID, in zone: OutlineZone = .unplaced, inside parent: SectionID? = nil, at index: Int? = nil,
        ids: inout IdentityMaker
    ) throws -> SectionID {
        guard let home = sectionHolding(id) else { throw EditError.noSuchScene }
        let holder = try addHolder(for: home, in: zone, inside: parent, at: index, ids: &ids)
        try moveScene(id, to: holder, at: 0, ids: &ids)
        return holder
    }

    /// An empty holder for something out of a section. It still speaks the language of that section, and is still about
    /// the same people.
    private mutating func addHolder(
        for home: SectionID, in zone: OutlineZone = .unplaced, inside parent: SectionID? = nil, at index: Int?, ids: inout IdentityMaker
    ) throws -> SectionID {
        let language = self.language(of: home), world = self.world(of: home)
        let holder = try addSection(role: .loose, in: zone, inside: parent, at: index, ids: &ids)
        if language != self.language(of: holder) { sections[holder]?.header.language = language }
        if world != self.world(of: holder) { sections[holder]?.header.world = world }
        return holder
    }

    /// Puts a scene that stands alone into a section, and lets go of its holder.
    ///
    /// Language and story world are those of the place a scene is in, as for every scene that moves. Its words keep
    /// their own language.
    public mutating func moveLooseScene(
        from holder: SectionID, to target: SectionID, at index: Int, ids: inout IdentityMaker
    ) throws {
        guard let section = sections[holder], let scene = section.looseScene, holder != target else { throw EditError.noSuchScene }
        guard sections[target] != nil else { throw EditError.noSuchSection }
        sections[holder] = ProjectSection(header: section.header, opening: section.opening, scenes: [scene])
        try moveScene(scene.id, to: target, at: index, ids: &ids)
        sections[target]?.header.absorbedSections += section.header.absorbedSections
        try deleteSection(holder)
    }
}

// MARK: - Setting words loose

extension Project {
    public struct SetLoose: Hashable, Sendable {
        /// The holders of the new scenes, in the order their words stood in.
        public let holders: [SectionID]
        /// Where the words were.
        public let caret: Int
    }

    /// Whether there is something in a range that can wait as a scene of its own.
    public func canSetLoose(_ range: Range<Int>, in id: SectionID) -> Bool {
        guard let section = sections[id], ProjectForm.named(form).usesScenes || !section.scenes.isEmpty else { return false }
        let parts = section.looseParts(range)
        // A scene that is loose already has nowhere to go.
        return !parts.isEmpty && !(section.looseScene != nil && parts.allSatisfy(\.isWhole))
    }

    /// Takes words out of a section and makes them a scene of their own, at the end of Not placed.
    ///
    /// Nothing is copied: the paragraphs themselves go, with their identities, so whatever is said about them goes along.
    /// Only a paragraph of which a part stays is split. Words from several scenes become as many, because the author
    /// parted them. A whole scene goes as `setAside` takes it, with its title, note and label.
    @discardableResult
    public mutating func setLoose(_ range: Range<Int>, in id: SectionID, ids: inout IdentityMaker) throws -> SetLoose {
        guard canSetLoose(range, in: id), let parts = sections[id]?.looseParts(range) else { throw EditError.noSuchScene }
        let index = outline[.unplaced].count
        var holders: [SectionID] = [], caret = 0
        for part in parts.reversed() {
            if part.isWhole, let scene = part.scene {
                holders.append(try setAside(scene, at: index, ids: &ids))
                caret = part.range.lowerBound
            } else {
                let (blocks, place) = try takeOut(part, of: id, ids: &ids), holder = try addHolder(for: id, at: index, ids: &ids)
                sections[holder]?.insertScene(ProjectScene(header: SceneHeader(record: SceneRecord(id: ids.make())), blocks: blocks), at: 0)
                holders.append(holder)
                caret = place
            }
        }
        return SetLoose(holders: holders.reversed(), caret: min(caret, max(0, (sections[id]?.length ?? 1) - 1)))
    }

    /// - Returns: the paragraphs, and where they were.
    private mutating func takeOut(_ part: ProjectSection.LoosePart, of id: SectionID, ids: inout IdentityMaker) throws -> ([TextBlock], Int) {
        let context = EditContext(language: language)
        func text(at position: Int, _ project: Project) -> (before: Int, after: Int, isInside: (start: Bool, end: Bool)) {
            guard let section = project.sections[id] else { return (0, 0, (false, false)) }
            let place = section.location(at: position), units = Array((section.block(place.block)?.plainText ?? "").utf16)
            return (
                units[..<place.offset].reversed().prefix(while: \.isBlank).count, units[place.offset...].prefix(while: \.isBlank).count,
                (place.offset > 0, place.offset < units.count)
            )
        }
        var low = part.range.lowerBound, high = part.range.upperBound
        let head = text(at: low, self), tail = text(at: high, self)
        let isWithinOne = head.isInside.start && tail.isInside.end && sections[id]?.location(at: low).block == sections[id]?.location(at: high).block
        // The space on either side was one between words. What stays needs one of them if it is joined, and none if not.
        if tail.isInside.end {
            let spaces = isWithinOne && head.before == 0 ? 0 : tail.after
            try edit(id) { $0.replace(high..<high + spaces, with: .paragraphBreak, in: context, ids: &ids) }
        }
        if head.isInside.start {
            let spaces = isWithinOne ? 0 : head.before
            try edit(id) { $0.replace(low - spaces..<low, with: .paragraphBreak, in: context, ids: &ids) }
            low += 1 - spaces
            high += 1 - spaces
        }
        guard var section = sections[id] else { throw EditError.noSuchSection }
        let taken = section.removeBlocks(from: section.location(at: low).block, through: section.location(at: high).block, ids: &ids)
        sections[id] = section
        if isWithinOne { try edit(id) { $0.replace(low - 1..<low, with: .nothing, in: context, ids: &ids) } }
        // At the end of a scene the author stays below its last words, and not in the next one.
        return (taken.blocks, isWithinOne || taken.wereLast ? max(0, low - 1) : low)
    }
}

private extension UInt16 {
    /// A space of any kind, or a line break within a paragraph.
    var isBlank: Bool { Unicode.Scalar(self)?.properties.isWhitespace ?? false }
}

private extension ProjectSection {
    /// What a range has of one scene, without what is blank around it.
    struct LoosePart {
        /// Nil for what stands before the first scene.
        let scene: SceneID?
        let range: Range<Int>
        /// Nothing but blank lines stays behind.
        let isWhole: Bool
    }

    func looseParts(_ range: Range<Int>) -> [LoosePart] {
        var parts: [LoosePart] = [], position = 0
        for (scene, blocks) in [(nil, opening)] + scenes.map({ ($0.id, $0.blocks) }) as [(SceneID?, [TextBlock])] {
            var low: Int?, high = 0, isWhole = true
            for block in blocks {
                let units = Array(block.plainText.utf16), start = position
                position += units.count + 1
                guard let first = units.firstIndex(where: { !$0.isBlank }), let last = units.lastIndex(where: { !$0.isBlank }) else { continue }
                let from = max(range.lowerBound - start, 0), to = min(range.upperBound - start, units.count)
                let words = from < to ? units[from..<to] : []
                guard let begin = words.firstIndex(where: { !$0.isBlank }), let end = words.lastIndex(where: { !$0.isBlank }) else {
                    isWhole = false
                    continue
                }
                // Blank room at the edge of a paragraph goes with it.
                if low == nil { low = start + (begin == first ? 0 : begin) }
                high = start + (end == last ? units.count : end + 1)
                if begin != first || end != last { isWhole = false }
            }
            if let low { parts.append(LoosePart(scene: scene, range: low..<high, isWhole: isWhole)) }
        }
        return parts
    }

    /// Paragraphs of one scene, or of what stands before the first.
    mutating func removeBlocks(from first: BlockID, through last: BlockID, ids: inout IdentityMaker) -> (blocks: [TextBlock], wereLast: Bool) {
        var opening = opening, scenes = scenes, taken: [TextBlock] = [], wereLast = false
        func take(_ blocks: [TextBlock]) -> [TextBlock]? {
            guard let low = blocks.firstIndex(where: { $0.id == first }), let high = blocks.firstIndex(where: { $0.id == last }), low <= high else { return nil }
            taken = Array(blocks[low...high])
            wereLast = low > 0 && high == blocks.count - 1
            return Array(blocks[..<low] + blocks[(high + 1)...])
        }
        if let rest = take(opening) { opening = rest }
        for index in scenes.indices {
            if let rest = take(scenes[index].blocks) { scenes[index] = ProjectScene(header: scenes[index].header, blocks: rest) }
        }
        if opening.isEmpty, scenes.isEmpty { opening = [TextBlock(id: ids.make())] }
        setContent(opening: opening, scenes: scenes)
        return (taken, wereLast)
    }
}
