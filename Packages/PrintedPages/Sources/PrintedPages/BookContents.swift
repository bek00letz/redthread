import Foundation
import ProjectModel

// What of a project is in the book, in which order, and what stands above each part of it. Pages and e-books go by this,
// so that neither can name a chapter or leave something out in its own way.

package struct BookContents {
    /// In one line each.
    package let title: String, author: String
    /// The author has written no title page, but there is something to put on one.
    package var needsTitlePage: Bool { !sections.contains { $0.zone == .front && $0.isTitlePage } && !(title.isEmpty && author.isEmpty) }
    /// Those that have their place in the book, as they are read.
    package private(set) var sections: [BookSection] = []

    package init(_ project: Project, report: inout PageReport) {
        title = Self.line(project.title.string)
        author = Self.line(project.author.string)
        let numbers = project.sectionNumbers
        func add(_ node: OutlineNode, _ zone: OutlineZone, _ depth: Int, _ result: inout [BookSection]) {
            if let section = project.sections[node.section] {
                let made = BookSection(section, in: project, number: numbers[node.section], zone: zone, depth: depth)
                if let made {
                    report.add(.sceneTitles, count: made.scenes.count { !$0.title.isEmpty })
                    result.append(made)
                } else {
                    report.add(.emptySections)
                }
            } else {
                report.add(.missingSections)
            }
            for child in node.children { add(child, zone, depth + 1, &result) }
        }
        for zone in [OutlineZone.front, .body, .back] {
            for node in project.outline[zone] { add(node, zone, 0, &sections) }
        }
        report.add(.unplacedSections, count: project.outline.sections(in: .unplaced).count)
    }

    static func line(_ words: String) -> String { words.split(whereSeparator: \.isNewline).joined(separator: " ") }
}

package struct BookSection {
    package let id: SectionID, role: SectionRole, zone: OutlineZone
    /// 0 for a part and for a chapter outside of one.
    package let depth: Int
    package let language: LanguageTag
    /// What stands above the title: "Chapter 3".
    package let name: String?
    package let title: String
    package let opening: [TextBlock]
    /// Those with something written in them.
    package let scenes: [ProjectScene]
    /// What stands above each of them: "Scene 2" in an act of a play. Nil where nothing does.
    package let sceneNames: [String?]
    package let noteCount: Int

    package var isTitlePage: Bool { role == .titlePage }
    /// Only a few words, which stand alone.
    package var isDisplay: Bool {
        isTitlePage || [.dedication, .epigraph].contains(role) || [.part, .act].contains(role) && opening.isEmpty && scenes.isEmpty
    }
    package var isCentred: Bool { isTitlePage || role == .dedication }
    /// What an ordinary paragraph looks like here, where that isn't as in the rest of the book.
    package var usualKind: BlockKind? { role == .epigraph ? .epigraph : nil }
    /// What a list of contents says. Empty for a dedication, say, that has no title.
    package var nameInContents: String { title.isEmpty ? name ?? "" : BookContents.line(title) }

    /// Nil if there is nothing in it.
    fileprivate init?(_ section: ProjectSection, in project: Project, number: Int?, zone: OutlineZone, depth: Int) {
        let header = section.header
        // A single empty paragraph only holds the place of text to come.
        opening = section.opening.count == 1 && section.opening[0].length == 0 ? [] : section.opening
        scenes = section.scenes.filter { !$0.isUnwritten }
        title = header.title.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty || !opening.isEmpty || !scenes.isEmpty else { return nil }
        (id, role, self.zone, self.depth) = (section.id, header.role, zone, depth)
        language = header.language ?? project.language
        name = header.role.lineAboveTitle(title, number: number, language: language)
        noteCount = section.noteCount
        let isEnglish = language.isEnglish
        // One scene alone needs no number, and neither does one whose first line says it.
        let isCounted = scenes.count > 1 && zone == .body && ProjectForm.named(project.form).pageLayout == .stagePlayPages
        sceneNames = scenes.enumerated().map { index, scene in
            let first = scene.blocks.first.map { [.heading, .sceneHeading].contains($0.kind) ? $0.plainText.lowercased() : "" } ?? ""
            if !isCounted || first.hasPrefix("scene ") { return nil }
            return isEnglish ? "Scene \(index + 1)" : "\(index + 1)"
        }
    }
}

/// A list of contents as a tree, from chapters that only know how deep they are.
package func nested<Entry, Node>(_ entries: ArraySlice<Entry>, depth: (Entry) -> Int, _ make: (Entry, [Node]) -> Node) -> [Node] {
    var result: [Node] = [], rest = entries
    while let first = rest.popFirst() {
        let inside = rest.prefix { depth($0) > depth(first) }
        rest = rest.dropFirst(inside.count)
        result.append(make(first, nested(inside, depth: depth, make)))
    }
    return result
}
