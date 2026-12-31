extension SectionRole {
    /// Counted when there can be many of them: chapter 3, act 2.
    public var isCounted: Bool { [.part, .chapter, .story, .essay, .poem, .script, .act, .spread].contains(self) }
}

extension Project {
    /// The number of every counted section that has its place. Chapters are counted through the whole body, across parts,
    /// the way books number them.
    public var sectionNumbers: [SectionID: Int] {
        var numbers: [SectionID: Int] = [:]
        for zone in OutlineZone.allCases where zone != .unplaced {
            var counts: [SectionRole: Int] = [:]
            for id in outline.sections(in: zone) {
                guard let role = sections[id]?.header.role, role.isCounted else { continue }
                counts[role, default: 0] += 1
                numbers[id] = counts[role]
            }
        }
        return numbers
    }
}
