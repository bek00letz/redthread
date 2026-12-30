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
        try add(ProjectForm.named(project.form).usualSection, from: current, at: place)
    }
}
