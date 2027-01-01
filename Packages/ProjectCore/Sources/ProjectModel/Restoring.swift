import Foundation

extension Project {
    /// Makes this project what it was. It stays the same project, whatever identity the old one carries, and what the
    /// author has said about words that are there again stays said. If the old one has no board, it says nothing about it:
    /// it is from before the first pin, or an older program made it. The board then stays as it is.
    /// - Parameter isApart: the old one was not what this one was before. Each of them went on by itself, as when a file was
    ///   changed elsewhere and the author took that one first. So nobody took back what only the old one has.
    public mutating func goBack(to old: Project, isApart: Bool = false) {
        let id = self.id, decisions = decisions(goingBackTo: old, isApart: isApart), board = old.board ?? self.board
        self = old
        self.board = board
        self.id = id
        self.decisions = decisions
    }

    /// The old ones as they were then, except those the author took back or replaced since, and after them the ones given
    /// since. One that was taken back returns only if its words do too: it may have been taken back because they were gone.
    /// Going back a second time changes nothing.
    private func decisions(goingBackTo old: Project, isApart: Bool) -> [Decision] {
        let now = Set(decisions.map(\.id)), then = Set(old.decisions.map(\.id))
        if isApart {
            // Where both say something of the same, the last one counts, and that is the one the author goes back to.
            let others = old.located(decisions.filter { !then.contains($0.id) })
            return others.filter { one in !old.decisions.contains { $0.saysTheSame(as: one) } } + old.decisions
        }
        let gone = old.decisions.filter { !now.contains($0.id) }, new = decisions.filter { !then.contains($0.id) }
        let stillHere = Set(located(gone).map(\.id)), returning = Set(old.located(gone).map(\.id)).subtracting(stillHere)
        return old.decisions.filter { now.contains($0.id) || returning.contains($0.id) } + old.located(new)
    }

    /// Those decisions whose words are in this project, with their passages where the words are.
    private func located(_ decisions: [Decision]) -> [Decision] {
        guard !decisions.isEmpty else { return [] }
        let written = texts.compactMap { text in
            switch text.place {
            case .block, .itemName, .itemOtherName: Written(text.text.string)
            default: nil
            }
        }
        return decisions.compactMap { located($0, among: written) }
    }

    private func located(_ decision: Decision, among written: [Written]) -> Decision? {
        func isHere(_ name: ExactString) -> Bool {
            let name = Written(name.string)
            return written.contains { $0.has(name) }
        }
        func isHere(_ subject: Subject) -> Bool {
            switch subject.form {
            case .section: home(of: SectionID(subject.uuid)) != nil
            case .scene: home(of: SceneID(subject.uuid)) != nil
            // Somebody in the story may be known by name only.
            default: true
            }
        }
        // How a word is spelled is said of the book, whether or not the word is in it right now.
        if decision.kind == .spelledRight { return decision }
        let hasWorld = decision.world.map { world in worlds.contains { $0.id == world } } ?? true
        // Nothing else in the book would say that somebody tells it, so that is never left behind.
        if decision.isAboutTelling { return hasWorld ? decision : nil }
        guard hasWorld, decision.subjects.allSatisfy(isHere),
              decision.names.allSatisfy(isHere) else { return nil }
        var result = decision
        result.passages = decision.passages.compactMap(located)
        return result.passages.count == decision.passages.count ? result : nil
    }

    /// The passage at its place, or at the only place in its paragraph that has the words.
    private func located(_ passage: Passage) -> Passage? {
        if stillReads(passage) { return passage }
        guard let block = sections.values.lazy.flatMap(\.blocks).compactMap({ $0.paragraph(passage.block) }).first,
              let place = block.plainText.onlyPlace(of: passage.quote.string) else { return nil }
        var result = passage
        result.range = place
        return result
    }

    /// Brings one section back as it was: its text, title, notes, labels and target. Everything else stays as it is now.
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

        var restored = section.claimed(&claims, &ids)
        bringLabels(of: &restored, from: old, &claims, &ids)
        if !isHere { insert(restored.id, where: id, wasIn: old.outline) }
        sections[restored.id] = restored
        if self.world(of: restored.id) != world, worlds.contains(where: { $0.id == world }) {
            sections[restored.id]?.header.world = world
        }
        returnPassages(from: old)
        return restored.id
    }

    /// A label that was removed since comes back to the list. If there is one with the same name by now, that one is
    /// used, as when pasting from another project. One that neither state knows is kept as it is.
    private mutating func bringLabels(
        of section: inout ProjectSection, from old: Project, _ claims: inout IdentityClaims, _ ids: inout IdentityMaker
    ) {
        var worn: Set<LabelID> = []
        section.changeLabels { worn.formUnion($0) }
        var known: [LabelID: LabelID] = [:]
        for (index, lost) in old.labels.enumerated()
        where worn.contains(lost.id) && !labels.contains(where: { $0.id == lost.id }) {
            if let same = labels.first(where: { $0.name == lost.name }) {
                known[lost.id] = same.id
            } else {
                var label = lost
                label.id = claims.keepOrReplace(lost.id, &ids)
                labels.insert(label, at: min(index, labels.count))
                known[lost.id] = label.id
            }
        }
        if known.isEmpty { return }
        section.changeLabels { worn in
            var seen: Set<LabelID> = []
            worn = worn.map { known[$0] ?? $0 }.filter { seen.insert($0).inserted }
        }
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

/// Words to look for names in. What somebody is called isn't always written like that: the text may have "MARTA", or "Dr. Vance"
/// where they are "Dr Vance", or "Tom and Marta Vance" where there is a Tom Vance. So every word of the name has to be there,
/// with whatever capitals and accents.
private struct Written {
    private let text: String
    private let words: Set<String>

    init(_ text: String) {
        self.text = text
        words = Set(text.uppercased().folding(options: [.diacriticInsensitive, .widthInsensitive, .caseInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }.map(String.init))
    }

    /// Some languages have no spaces between words, so there it is enough that the name is somewhere.
    func has(_ name: Written) -> Bool { text.contains(name.text) || !name.words.isEmpty && name.words.isSubset(of: words) }
}

extension Decision {
    /// Whether both are the same answer, given twice.
    fileprivate func saysTheSame(as other: Decision) -> Bool {
        var one = self
        one.id = other.id
        return one == other
    }
}
