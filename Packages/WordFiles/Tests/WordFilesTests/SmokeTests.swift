import Foundation
import ProjectModel
import Testing
@testable import WordFiles

@Test func opensWhatItWrote() throws {
    var ids = IdentityMaker()
    var project = Project(id: ids.make(), title: "The Salt Ferry", author: "A. Writer")
    let chapter = try project.addSection(role: .chapter, title: "The crossing", ids: &ids)
    let header = project.sections[chapter]!.header
    try project.setSection(ProjectSection(header: header, scenes: [
        ProjectScene(id: ids.make(), blocks: [TextBlock(id: ids.make(), text: "One.")]),
        ProjectScene(id: ids.make(), blocks: [TextBlock(id: ids.make(), text: "Two.")]),
    ]))
    let file = try WordExport.make(from: project) { _ in Data() }
    let manuscript = try WordManuscript.read(file.data)
    let result = try manuscript.makeProject(manuscript.structure(), ids: &ids)
    #expect(result.project.title == "The Salt Ferry")
    #expect(result.project.sections.values.first?.scenes.map { $0.blocks.map(\.plainText) } == [["One."], ["Two."]])
}
