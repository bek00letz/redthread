import Foundation
import ProjectModel

extension ProjectForm {
    /// What a project of this form is mostly made of, such as chapters.
    public var usualSection: Offer {
        offers.first { $0.place == .next } ?? Offer(role: .chapter, zone: .body, place: .next)
    }

    /// What a project can be made into. One that is something else already, such as a memoir, keeps that among them.
    public static func choices(with current: FormID) -> [FormID] {
        let usual: [FormID] = [.novel, .screenplay, .stagePlay]
        return usual.contains(current) ? usual : [current] + usual
    }

    /// The offer for a role, also if it is not in the list.
    func place(of role: SectionRole) -> Offer.Place { Self.bodyPlaces[role] ?? .next }
}

extension Project {
    /// The section an offer would only repeat, such as the dedication that is already there.
    /// One that was taken out of the book, to Not placed, does not count.
    public func existing(_ offer: ProjectForm.Offer) -> SectionID? {
        guard offer.isSingle else { return nil }
        return [OutlineZone.front, .body, .back].flatMap(outline.sections(in:)).first {
            sections[$0]?.header.role == offer.role
        }
    }
}

// MARK: - Adding

extension ProjectSession {
    /// Says what the project is: a novel, a screenplay, a play. No word changes, and one undo takes it back.
    public func setForm(_ form: FormID, at place: Place? = nil) throws {
        guard form != project.form else { return }
        try change(SectionNames.kindOfProject, at: place) { project, ids in
            try project.setForm(form, ids: &ids)
            return place
        }
    }

    /// Where a project opens that has no place to go back to: the first chapter of the body, or whatever there is. A part
    /// before it is only its heading.
    public var firstToWrite: SectionID? {
        let project = self.project
        func first(_ nodes: [OutlineNode]) -> SectionID? {
            for node in nodes {
                if let section = project.sections[node.section], section.header.role != .part { return section.id }
                if let inside = first(node.children) { return inside }
            }
            return nil
        }
        return first(project.outline[.body]) ?? project.outline.all.first { project.sections[$0] != nil }
    }

    /// Adds a section where it belongs, seen from the one the author is in.
    ///
    /// - A chapter goes after the current one, inside the same part.
    /// - A part begins at the current chapter and takes in those that follow, up to the next part.
    /// - A prologue comes first and an epilogue last. Front and back matter keep the form's order.
    @discardableResult
    public func add(_ offer: ProjectForm.Offer, from current: SectionID?, at place: Place? = nil) throws -> SectionID {
        var added: SectionID?
        try change("New \(SectionNames.name(of: offer.role).lowercased())", at: place) { project, ids in
            let id = switch offer.place {
            case .next: try Self.addNext(offer.role, after: current, to: &project, &ids)
            case .around: try Self.addPart(offer.role, from: current, to: &project, &ids)
            case .first: try project.addSection(role: offer.role, in: offer.zone, at: 0, ids: &ids)
            case .last: try project.addSection(role: offer.role, in: offer.zone, ids: &ids)
            case .listed: try Self.addListed(offer, to: &project, &ids)
            }
            added = id
            return Place(section: id, range: 0..<0)
        }
        guard let added else { throw EditError.noSuchSection }
        return added
    }

    /// How many of the body's own entries come before those that always stand last.
    private static func bodyEnd(_ project: Project) -> Int {
        let form = ProjectForm.named(project.form), body = project.outline[.body]
        let last = body.reversed().prefix { node in
            project.sections[node.section].map { form.place(of: $0.header.role) == .last } ?? false
        }
        return body.count - last.count
    }

    private static func addNext(
        _ role: SectionRole, after current: SectionID?, to project: inout Project, _ ids: inout IdentityMaker
    ) throws -> SectionID {
        let body = project.outline[.body], end = bodyEnd(project)
        func isPart(_ id: SectionID) -> Bool { project.sections[id]?.header.role == .part }
        var parent: SectionID?, index: Int?
        if let current, project.outline.zone(of: current) == .body {
            if isPart(current) {
                parent = current
            } else {
                parent = project.outline.parent(of: current)
                let siblings = parent.flatMap { project.outline.node($0)?.children } ?? body
                index = siblings.firstIndex { $0.section == current }.map { $0 + 1 }
                if parent == nil { index = min(index ?? end, end) }
            }
        } else if end > 0, isPart(body[end - 1].section) {
            parent = body[end - 1].section
        } else {
            index = end
        }
        return try project.addSection(role: role, inside: parent, at: index, ids: &ids)
    }

    private static func addPart(
        _ role: SectionRole, from current: SectionID?, to project: inout Project, _ ids: inout IdentityMaker
    ) throws -> SectionID {
        let form = ProjectForm.named(project.form), body = project.outline[.body], end = bodyEnd(project)
        guard let current, project.outline.zone(of: current) == .body,
              let index = body.firstIndex(where: { holds($0, current) }), index < end
        else { return try project.addSection(role: role, at: end, ids: &ids) }
        var moving: [SectionID] = [], start = index
        if body[index].section != current {
            // Inside a part. That part ends here, and the rest of it is the new one.
            let children = body[index].children
            let first = children.firstIndex { holds($0, current) } ?? children.count
            moving = children[first...].map(\.section)
            start = index + 1
        } else if let own = project.sections[current]?.header.role, own == .part || form.place(of: own) == .first {
            start = index + 1
        }
        if moving.isEmpty, project.sections[current]?.header.role != .part {
            moving = body[start..<end].prefix { project.sections[$0.section]?.header.role != .part }.map(\.section)
        }
        let id = try project.addSection(role: role, at: start, ids: &ids)
        for section in moving { try project.moveSection(section, to: .body, inside: id) }
        return id
    }

    private static func holds(_ node: OutlineNode, _ id: SectionID) -> Bool {
        node.section == id || node.children.contains { holds($0, id) }
    }

    private static func addListed(
        _ offer: ProjectForm.Offer, to project: inout Project, _ ids: inout IdentityMaker
    ) throws -> SectionID {
        let form = ProjectForm.named(project.form)
        let order = offer.zone == .front ? form.frontRoles : form.backRoles
        let own = order.firstIndex(of: offer.role) ?? order.count
        let index = project.outline[offer.zone].lastIndex { node in
            guard let role = project.sections[node.section]?.header.role else { return false }
            return (order.firstIndex(of: role) ?? order.count) < own
        }.map { $0 + 1 } ?? 0
        return try project.addSection(role: offer.role, in: offer.zone, at: index, ids: &ids)
    }
}

// MARK: - Naming and deleting

extension ProjectSession {
    public func canChange(_ id: ContentsItem.ID) -> Bool {
        guard isEditable, let section = id.section.flatMap({ project.sections[$0] }) else { return false }
        if case .scene(let scene, _) = id { return section.scenes.contains { $0.id == scene } }
        return true
    }

    /// Gives a section or scene another title. An empty one brings back what stands in for it.
    public func rename(_ item: ContentsItem, to title: String, at place: Place? = nil) throws {
        let title = ExactString(SectionNames.line(title))
        try change("Rename \(item.shortName)", at: place) { project, _ in
            switch item.id {
            case .zone: break
            case .section(let id):
                // The row of a scene without a home shows the scene's title.
                if let section = project.sections[id], section.title.isEmpty, let scene = section.looseScene {
                    try project.updateScene(scene.id) { $0.title = title }
                } else {
                    try project.updateSection(id) { $0.title = title }
                }
            case .scene(let id, _): try project.updateScene(id) { $0.title = title }
            }
            return place
        }
    }

    /// Deletes a section or scene with its text. Sections inside a part stay, in its place.
    /// - Returns: where the words at `place` are now, or what is nearest to them.
    @discardableResult
    public func delete(_ item: ContentsItem, at place: Place? = nil) throws -> Place? {
        try delete([item.id], named: item.shortName, at: place)
    }

    func delete(_ rows: [ContentsItem.ID], named name: String, at place: Place?) throws -> Place? {
        try change("Delete \(name)", at: place) { project, ids in
            let before = project
            for row in rows {
                switch row {
                case .zone: return place
                case .section(let id): try project.deleteSection(id)
                case .scene(let id, _): try project.deleteScene(id, ids: &ids)
                }
            }
            return place.map { Self.follow($0, from: before, to: project) }
        }
    }

    /// Where a place is after sections or scenes were moved or deleted: with its words, or where they were.
    static func follow(_ place: Place, from old: Project, to new: Project) -> Place {
        guard let section = old.sections[place.section] else { return place }
        let spot = section.location(at: place.range.lowerBound)
        for id in [place.section] + new.outline.all {
            guard let start = new.sections[id]?.position(of: spot.block) else { continue }
            let low = start + spot.offset
            // A selection inside one paragraph moves with it. A longer one may have been taken apart.
            let isWhole = section.location(at: place.range.upperBound).block == spot.block
            return Place(section: id, range: low..<(isWhole ? low + place.range.count : low))
        }
        if let same = new.sections[place.section] {
            let start = section.scenes.first { $0.blocks.contains { $0.id == spot.block } }?.blocks.first
                .flatMap { section.position(of: $0.id) } ?? place.range.lowerBound
            let end = max(0, same.length - 1), caret = min(start, end)
            return Place(section: place.section, range: caret..<caret)
        }
        return Place(section: new.nearest(to: place.section, in: old) ?? place.section, range: 0..<0)
    }
}

extension Project {
    /// The section to show when one is gone: what took its place in the same part of the project, or what was before.
    public func nearest(to gone: SectionID, in old: Project) -> SectionID? {
        let zone = old.outline.zone(of: gone).map(old.outline.sections(in:)) ?? []
        let index = zone.firstIndex(of: gone) ?? 0
        func isHere(_ id: SectionID) -> Bool { sections[id] != nil }
        return zone[index...].first(where: isHere) ?? zone[..<index].last(where: isHere)
            ?? outline.sections(in: .body).first(where: isHere) ?? outline.all.first(where: isHere)
    }
}

extension ContentsItem {
    /// What Undo and the menus call a row: its title, or what stands in for one. Short enough for a menu.
    public var shortName: String {
        let short = title.count > 32 ? title.prefix(30).trimmingCharacters(in: .whitespaces) + "…" : title
        return title == name ? short : "“\(short)”"
    }
}
