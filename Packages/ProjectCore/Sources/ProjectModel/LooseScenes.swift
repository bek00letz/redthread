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
        let language = self.language(of: home), world = self.world(of: home)
        let holder = try addSection(role: .loose, in: zone, inside: parent, at: index, ids: &ids)
        // It still speaks the language of its chapter, and is still about the same people.
        if language != self.language(of: holder) { sections[holder]?.header.language = language }
        if world != self.world(of: holder) { sections[holder]?.header.world = world }
        try moveScene(id, to: holder, at: 0, ids: &ids)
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
