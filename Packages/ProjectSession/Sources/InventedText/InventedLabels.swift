#if DEBUG || INVENTED_TEXT
import ProjectModel

extension InventedText {
    /// The novel with labels on chapters, on scenes and on one that has no place yet, and with a few targets.
    public static func labelled() throws -> Project {
        var project = try novel(), ids = IdentityMaker(Dice(41))
        let work = project.labels[0].id, done = project.labels[1].id
        let fact = project.addLabel(name: "Check a fact", color: .palette("sky"), ids: &ids)
        func section(_ title: ExactString) throws -> ProjectSection {
            guard let found = project.sections.values.first(where: { $0.title == title }) else { throw EditError.noSuchSection }
            return found
        }
        let crossing = try section("The crossing")
        try project.setLabel(done, of: .section(crossing.id))
        try project.setLabel(done, of: .scene(crossing.scenes[0].id))
        try project.setLabel(work, of: .scene(crossing.scenes[2].id))
        try project.setLabel(fact, of: .section(section("A letter under the chair").id))
        try project.setLabel(work, of: .section(section("Cut: the auction").id))
        project.wordTarget = 80_000
        project.dayTarget = 500
        return project
    }
}
#endif
