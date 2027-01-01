// Who tells a chapter by "I" is said of the chapter, or of a scene of it. So when chapters and scenes are split, joined or deleted,
// what was said has to go along. This is the one place where it does.

extension Decision {
    /// Whether it says who tells some of the book.
    public var isAboutTelling: Bool { kind == .toldBy || kind == .toldApart }
    /// The sections and scenes it hangs on.
    public var places: [Subject] { subjects.filter(\.isPlace) }
}

extension Subject {
    fileprivate var isPlace: Bool { form == .section || form == .scene }
}

extension Project {
    /// Whether a section or a scene is in the book, and not only its name in something it was joined into.
    public func stillHas(_ place: Subject) -> Bool {
        switch place.form {
        case .section: outline.node(SectionID(place.uuid)) != nil
        case .scene: sectionHolding(SceneID(place.uuid)) != nil
        default: false
        }
    }

    /// Whether the text of a section or a scene became a part of another one.
    public func isJoined(_ place: Subject) -> Bool {
        switch place.form {
        case .section: !stillHas(place) && home(of: SectionID(place.uuid)) != nil
        case .scene: !stillHas(place) && home(of: SceneID(place.uuid)) != nil
        default: false
        }
    }

    /// Lets what was said of who tells go along with the chapters and scenes, after a change that moved them about.
    ///
    /// - Both halves of what was split keep it.
    /// - Of two chapters that became one, each scene keeps what was said of it. What was part of a scene that isn't one any more has no
    ///   place of its own, so what was said of it stands apart, and is shown as lost.
    /// - Where all of it is deleted, who tells is said of the next place the same one tells.
    /// - Parameter heir: the next section the same one tells, if there is one.
    public mutating func keepTellers(since old: Project, ids: inout IdentityMaker, heir: (_ place: Subject, _ after: Project) -> SectionID?) {
        let kept = Set(old.decisions.filter(\.isAboutTelling).map(\.id))
        guard !kept.isEmpty, decisions.contains(where: { kept.contains($0.id) }), !isArranged(like: old) else { return }
        let was = Places(old), now = Places(self), after = self
        var apart: [Decision] = []
        for index in decisions.indices where kept.contains(decisions[index].id) && decisions[index].isAboutTelling {
            let before = decisions[index].places.filter(old.stillHas)
            func holds(_ place: Subject) -> Bool { decisions[index].subjects.contains(place) }
            func add(_ place: Subject) { if !holds(place) { decisions[index].subjects.insert(place, at: decisions[index].places.count) } }
            for place in before {
                let text = was.text[place] ?? []
                for new in now.order where new.form == place.form && was.text[new] == nil && Self.came(now.text[new] ?? [], from: text) { add(new) }
                if place.form == .section, !stillHas(place) {
                    // Its scenes are somewhere else by now.
                    for scene in now.order where now.section[scene].map(holds) == false {
                        if was.section[scene] == place || was.text[scene] == nil && Self.came(now.text[scene] ?? [], from: text) { add(scene) }
                    }
                } else if place.form == .section, now.scenes(of: place).contains(where: { scene in was.section[scene].map { !holds($0) && !stillHas($0) } ?? false }) {
                    // Another chapter was joined to it, of which nobody has said this.
                    let own = now.scenes(of: place).filter { was.section[$0] == place }
                    if !own.isEmpty { decisions[index].subjects.removeAll { $0 == place } }
                    own.forEach(add)
                }
            }
            for place in before where isJoined(place) {
                let home: [Subject] = switch place.form {
                case .scene: self.home(of: SceneID(place.uuid)).map { home in
                    switch home {
                    case .scene(let scene, let section): [.scene(scene), .section(section)]
                    case .opening(let section): [.section(section)]
                    }
                } ?? []
                default: self.home(of: SectionID(place.uuid)).map { [.section($0)] } ?? []
                }
                guard !home.contains(where: holds), place.form == .scene || !now.text.keys.contains(where: { was.section[$0] == place && holds($0) }) else { continue }
                var lost = decisions[index]
                lost.id = ids.make()
                lost.subjects.removeAll { $0.isPlace && $0 != place }
                apart.append(lost)
                decisions[index].subjects.removeAll { $0 == place }
            }
            if decisions[index].kind == .toldBy, !decisions[index].places.contains(where: stillHas), let next = before.compactMap({ heir($0, after) }).first { add(.section(next)) }
        }
        decisions.removeAll { kept.contains($0.id) && $0.isAboutTelling && $0.places.isEmpty }
        decisions += apart
    }

    private func isArranged(like other: Project) -> Bool {
        outline == other.outline && sections.allSatisfy { id, section in other.sections[id].map { $0.scenes.elementsEqual(section.scenes) { $0.id == $1.id } } ?? false }
    }

    /// Whether all there is was a part of that.
    private static func came(_ blocks: [TextBlock], from old: [TextBlock]) -> Bool {
        func text(_ blocks: [TextBlock]) -> String { blocks.map(\.plainText).filter { !$0.isEmpty }.joined(separator: "\n") }
        let new = text(blocks)
        return !new.isEmpty && (text(old).contains(new) || Set(blocks.map(\.id)).isSubset(of: Set(old.map(\.id))))
    }

    private struct Places {
        var text: [Subject: [TextBlock]] = [:]
        /// As they come in the book.
        var order: [Subject] = []
        /// Of every scene.
        var section: [Subject: Subject] = [:]

        init(_ project: Project) {
            for id in project.outline.all {
                guard let section = project.sections[id] else { continue }
                order.append(.section(id))
                text[.section(id)] = section.blocks
                for scene in section.scenes {
                    order.append(.scene(scene.id))
                    (text[.scene(scene.id)], self.section[.scene(scene.id)]) = (scene.blocks, .section(id))
                }
            }
        }

        func scenes(of place: Subject) -> [Subject] { order.filter { section[$0] == place } }
    }
}
