#if DEBUG || INVENTED_TEXT
import Foundation
import ProjectFile
import ProjectModel

extension InventedText {
    /// The small novel with two older versions of itself, and every kind of change since.
    public static func novelWithVersions(now: Date = .now) throws -> ProjectPackage {
        var package = ProjectPackage(project: try novel()), ids = IdentityMaker(Dice(11))
        func id(_ title: ExactString) throws -> SectionID {
            guard let id = package.project.sections.values.first(where: { $0.title == title })?.id else { throw EditError.noSuchSection }
            return id
        }
        func replace(_ old: String, _ new: String, in section: SectionID) throws {
            let text = (package.project.sections[section]?.plainText ?? "") as NSString, range = text.range(of: old)
            guard range.location != NSNotFound else { throw EditError.noSuchSection }
            _ = try package.project.type(new, replacing: range.location..<range.upperBound, in: section, ids: &ids)
        }
        let crossing = try id("The crossing"), letter = try id("A letter under the chair"), bells = try id("Three bells for the door")
        _ = package.keepVersion(named: "First draft", at: now.addingTimeInterval(-9 * 86400), ids: &ids)

        try replace("thirty-one years", "most of his life", in: crossing)
        _ = package.keepVersion(named: "Before the trip to the coast", at: now.addingTimeInterval(-86400), ids: &ids)

        try replace("wet to the knee", "soaked through", in: crossing)
        try replace("Eight of the chairs were taken by people who had plainly crossed before, because they had brought cushions.", "", in: crossing)
        try replace("On the last page there was a different hand.", "On the last page there was a different hand, and it was not a steady one.", in: crossing)
        try replace("There was no wind on the morning the bells rang by themselves.", "Somebody had oiled the hinges.", in: bells)
        try package.project.updateSection(bells) { $0.title = "The door" }
        _ = try package.project.deleteSection(letter)
        let new = try package.project.addSection(role: .chapter, title: "Slack water", ids: &ids)
        _ = try package.project.type("For an hour nothing moved at all.", replacing: 0..<0, in: new, ids: &ids)
        return package
    }
}
#endif
