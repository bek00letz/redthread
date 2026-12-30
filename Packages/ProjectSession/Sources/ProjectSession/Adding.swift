import ProjectModel

extension ProjectSession {
    /// Whether there is nothing in the project that anyone wrote. Closing such a project asks nothing.
    public var isBlank: Bool {
        project.sections.count <= 1 && project.sections.values.allSatisfy { $0.title.isEmpty && $0.length <= 1 }
    }

    /// Adds a chapter, or whatever this kind of project is made of, after the one the author is in.
    /// From a part's own page it goes to the end of that part, and from front or back matter to the end of the book.
    @discardableResult
    public func addChapter(after current: SectionID?, at place: Place? = nil) throws -> SectionID {
        var added: SectionID?
        let role = ProjectForm.named(project.form).bodyRoles.first ?? .chapter
        try change("New \(role.name.string)", at: place) { project, ids in
            let body = project.outline[.body]
            func holdsOthers(_ id: SectionID) -> Bool { project.sections[id]?.header.role == .part }
            var parent: SectionID?, index: Int?
            func holds(_ nodes: [OutlineNode], _ id: SectionID) -> Bool {
                nodes.contains { $0.section == id || holds($0.children, id) }
            }
            if let current, holds(body, current) {
                if holdsOthers(current) {
                    parent = current
                } else {
                    parent = project.outline.parent(of: current)
                    let siblings = parent.flatMap { project.outline.node($0)?.children } ?? body
                    index = siblings.firstIndex { $0.section == current }.map { $0 + 1 }
                }
            } else if let last = body.last, holdsOthers(last.section) {
                parent = last.section
            }
            let id = try project.addSection(role: role, inside: parent, at: index, ids: &ids)
            added = id
            return Place(section: id, range: 0..<0)
        }
        guard let added else { throw EditError.noSuchSection }
        return added
    }
}
