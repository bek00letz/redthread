import Foundation

extension Project {
    /// Makes this project what it was. It stays the same project, whatever identity the old one carries.
    public mutating func goBack(to old: Project) {
        let id = self.id
        self = old
        self.id = id
    }

    /// Brings one section back as it was: its text, title and notes. Everything else stays as it is now.
    ///
    /// A section that is still here stays where it is. One that is gone returns beside its old neighbours,
    /// without the sections it held. An identity that something else has by now, such as a scene that was moved
    /// to another chapter, stays there, and the text that comes back gets a new one.
    /// - Returns: the section's identity, which is a new one if the old was joined into another section.
    @discardableResult
    public mutating func restoreSection(
        _ id: SectionID, from old: Project, ids: inout IdentityMaker
    ) throws -> SectionID {
        guard var section = old.sections[id] else { throw EditError.noSuchSection }
        let isHere = outline.node(id) != nil
        var claims = IdentityClaims(used: Set(collectIdentities(excluding: id)))
        if isHere { claims.used.remove(id.uuid) }

        // What it took from the project it was in has to come along where this one differs.
        if section.header.language == nil, old.language != language { section.header.language = old.language }
        let world = old.world(of: id)
        if !worlds.contains(where: { $0.id == world }), let lost = old.worlds.first(where: { $0.id == world }),
           claims.claimIfFree(world.uuid) {
            worlds.append(lost)
        }
        if let own = section.header.world, !worlds.contains(where: { $0.id == own }) { section.header.world = nil }

        let restored = section.claimed(&claims, &ids)
        if !isHere { insert(restored.id, where: id, wasIn: old.outline) }
        sections[restored.id] = restored
        if self.world(of: restored.id) != world, worlds.contains(where: { $0.id == world }) {
            sections[restored.id]?.header.world = world
        }
        returnPassages(from: old)
        return restored.id
    }

    /// Finds the place a section had, as far as its neighbours still tell.
    private mutating func insert(_ new: SectionID, where id: SectionID, wasIn old: Outline) {
        guard let zone = OutlineZone.allCases.first(where: { old[$0].contains { $0.all.contains(id) } }) else {
            outline[.unplaced].append(OutlineNode(new))
            return
        }
        // If the part it was in is gone too, it goes where that part was.
        var gone = id, parent = old.parent(of: id)
        while let missing = parent, outline.node(missing) == nil {
            gone = missing
            parent = old.parent(of: missing)
        }
        let before = parent.flatMap { old.node($0)?.children } ?? old[zone]
        let now = parent.flatMap { outline.node($0)?.children } ?? outline[zone]
        let place = before.firstIndex { $0.section == gone } ?? before.count
        func position(_ node: OutlineNode) -> Int? { now.firstIndex { $0.section == node.section } }
        let index = before[..<place].reversed().lazy.compactMap(position).first.map { $0 + 1 }
            ?? before[place...].lazy.compactMap(position).first ?? now.count
        let node = OutlineNode(new, extras: old.node(id)?.extras ?? JSONObject())
        if let parent {
            _ = outline.changeSiblings(of: parent) { nodes, at in nodes[at].children.insert(node, at: index) }
        } else {
            outline[zone].insert(node, at: index)
        }
    }

    /// Where a decision lost its words and the words are back now, it finds them again.
    private mutating func returnPassages(from old: Project) {
        for index in decisions.indices {
            guard let before = old.decisions.first(where: { $0.id == decisions[index].id }) else { continue }
            for (number, passage) in before.passages.enumerated() where decisions[index].passages.indices.contains(number) {
                if !stillReads(decisions[index].passages[number]), stillReads(passage) {
                    decisions[index].passages[number] = passage
                }
            }
        }
    }
}
