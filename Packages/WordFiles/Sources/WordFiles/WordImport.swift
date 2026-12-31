import Foundation
import ProjectFile
import ProjectModel

/// A new project made from a Word file, with its pictures and the full report.
public struct WordImport: Sendable {
    public let project: Project
    public let pictures: [AssetName: Data]
    /// Everything from reading the file and from dividing it.
    public let report: WordReport
    /// Where each paragraph of the manuscript is now, so a line of the report can lead to it.
    /// Paragraphs that became titles or breaks are not listed.
    public let blocks: [Int: BlockID]
    /// Which place of the structure each section and scene began at. One that began without a place is not listed.
    public let sections: [SectionID: Int]
    public let scenes: [SceneID: Int]

    /// Ready to be saved wherever the author likes.
    public func package() throws -> ProjectPackage {
        var package = ProjectPackage(project: project)
        for (name, data) in pictures { _ = try package.addPicture(data, fileExtension: name.fileExtension) }
        return package
    }
}

extension WordManuscript {
    /// Makes the project, divided the way the author agreed to.
    public func makeProject(
        _ structure: WordStructure, title: String? = nil, author: String? = nil, form: FormID? = nil,
        ids: inout IdentityMaker
    ) throws -> WordImport {
        var builder = ProjectBuilder(manuscript: self, structure: structure, form: form ?? self.form)
        return try builder.build(title: title, author: author, ids: &ids)
    }
}

private struct ProjectBuilder {
    private struct OpenScene {
        var title = ""
        var note = ""
        var blocks: [(paragraph: Int, block: DraftBlock)] = []
        /// The place it began at.
        var place: Int?
        var isEmpty: Bool { title.isEmpty && note.isEmpty && blocks.isEmpty }
    }

    private struct OpenSection {
        var role: SectionRole
        var zone: OutlineZone
        var depth: Int
        var title = ""
        var note = ""
        /// The file itself says where scenes begin in it.
        var isMarked = false
        /// The heading level of its title. Headings in its text count from there.
        var level: Int
        var place: Int?
        var opening: [(paragraph: Int, block: DraftBlock)] = []
        var scenes: [OpenScene] = []
    }

    let manuscript: WordManuscript
    let structure: WordStructure
    let form: FormID
    let rules: ProjectForm
    private var report: WordReport
    private var sections: [OpenSection] = []
    private var placesOfSections: [SectionID: Int] = [:]
    private var placesOfScenes: [SceneID: Int] = [:]

    init(manuscript: WordManuscript, structure: WordStructure, form: FormID) {
        self.manuscript = manuscript
        self.structure = structure
        self.form = form
        rules = .named(form)
        report = manuscript.report
    }

    mutating func build(title: String?, author: String?, ids: inout IdentityMaker) throws -> WordImport {
        divide()
        // A file made here says what the book is called, also when it has no name yet.
        let nameOnTitlePage = manuscript.isOurs ? nil : sections.first { $0.role == .titlePage && !$0.title.isEmpty }?.title
        var project = Project(
            id: ids.make(), title: ExactString(title ?? manuscript.title ?? nameOnTitlePage ?? ""),
            author: ExactString(author ?? manuscript.author ?? ""), language: manuscript.language, form: form
        )
        var blocks: [Int: BlockID] = [:]
        var parents: [(depth: Int, zone: OutlineZone, id: SectionID)] = []
        for section in sections {
            parents.removeAll { $0.depth >= section.depth || $0.zone != section.zone }
            let id = try project.addSection(
                role: section.role, title: ExactString(section.title), in: section.zone, inside: parents.last?.id, ids: &ids
            )
            parents.append((section.depth, section.zone, id))
            placesOfSections[id] = section.place
            try fill(id, with: section, in: &project, &blocks, &ids)
        }
        report.add(.sections, count: sections.count)
        report.add(.sceneBreaks, count: sections.reduce(0) { $0 + max(0, $1.scenes.count - 1) })
        let paragraphs = manuscript.paragraphs
        report.describePlaces { WordManuscript.beginning(of: $0, in: paragraphs) }
        let used = project.pictures
        return WordImport(
            project: project, pictures: manuscript.pictures.filter { used.contains($0.key) }, report: report, blocks: blocks,
            sections: placesOfSections, scenes: placesOfScenes
        )
    }

    // MARK: Dividing

    private mutating func divide() {
        let places = Dictionary(structure.places.map { ($0.paragraph, $0) }, uniquingKeysWith: { first, _ in first })
        let drafts = manuscript.drafts
        for (index, draft) in drafts.enumerated() {
            if draft.marks.contains(.titles) { continue }
            if draft.role == .privateDecision {
                report.add(.privateDecisions, at: .init(paragraph: index), text: draft.block.plain)
                continue
            }
            let place = places[index]
            if draft.startsPage, index > 0 {
                let next = drafts[index...].firstIndex { !$0.isBlank } ?? index
                let isUsed = (index...next).contains { places[$0]?.choice.isSection == true }
                if !isUsed { report.add(.pageBreaks, at: .init(paragraph: index)) }
            }
            var isTaken = false
            switch place?.choice {
            case .section(let role, let zone, let depth)?:
                begin(role, zone, depth, isMarked: place?.reasons == [.marked])
                sections[sections.count - 1].place = index
                if place?.usesParagraphAsTitle == true {
                    takeTitle(draft, index)
                    isTaken = true
                } else if draft.marks.contains(.scene) {
                    beginScene()
                    // A section without a title may open with the title of its first scene.
                    if draft.role == .sceneTitle {
                        takeSceneTitle(draft, index)
                        isTaken = true
                    }
                }
            case .scene?:
                beginScene(at: index)
                if place?.usesParagraphAsTitle == true {
                    takeSceneTitle(draft, index)
                    isTaken = true
                } else {
                    isTaken = place?.reasons.contains(where: \.isSign) == true
                }
            case .text?, nil:
                // The sign above a scene that is marked itself. The mark says it all.
                isTaken = draft.role == .sceneBreak && index + 1 < drafts.count && drafts[index + 1].marks.contains(.scene)
            }
            if isTaken { continue }
            if draft.role == .privateNote {
                addNote(draft.block.plain)
                continue
            }
            if draft.isBlank, !manuscript.isOurs, structure.blankLines == .spacing {
                report.add(.blankLines, at: .init(paragraph: index))
                continue
            }
            add(draft, index)
        }
        if !manuscript.isOurs { trim() }
        sections.removeAll { section in
            section.title.isEmpty && section.note.isEmpty && section.opening.isEmpty
                && section.scenes.allSatisfy(\.isEmpty) && !section.isMarked
        }
        if sections.isEmpty { begin(rules.bodyRoles.first ?? .chapter, .body, 0, isMarked: false) }
    }

    private mutating func begin(_ role: SectionRole, _ zone: OutlineZone, _ depth: Int, isMarked: Bool) {
        // The form knows better what a piece is called: a chapter of a story collection is a story.
        let own = role == .chapter && !isMarked && zone == .body && !rules.bodyRoles.contains(.chapter)
            ? rules.bodyRoles.first ?? role : role
        sections.append(OpenSection(role: own, zone: zone, depth: depth, isMarked: isMarked, level: depth + 1))
    }

    /// Text before anything was said about sections still needs one.
    private mutating func currentSection() -> Int {
        if sections.isEmpty { begin(rules.bodyRoles.first ?? .chapter, .body, 0, isMarked: false) }
        return sections.count - 1
    }

    private mutating func beginScene(at place: Int? = nil) {
        let section = currentSection()
        if let last = sections[section].scenes.last, last.isEmpty {
            sections[section].scenes[sections[section].scenes.count - 1].place = place ?? last.place
            return
        }
        sections[section].scenes.append(OpenScene(place: place))
    }

    private mutating func takeTitle(_ draft: DraftParagraph, _ index: Int) {
        let section = currentSection()
        let words = draft.block.plain
        sections[section].title = manuscript.isOurs ? words : words.trimmingCharacters(in: .whitespaces)
        if let level = draft.headingLevel { sections[section].level = level }
        if draft.block.inlines.contains(where: { if case .text(let run) = $0 { !run.styles.isEmpty || run.link != nil } else { false } }) {
            report.add(.titleFormatting, at: .init(paragraph: index), text: words)
        }
        // A title is only words. What else was in it goes right below.
        let others = draft.block.inlines.filter { !$0.isText }
        guard !others.isEmpty else { return }
        report.add(.titleElements, count: others.count, at: .init(paragraph: index), text: words)
        var paragraph = DraftParagraph()
        paragraph.block.inlines = others
        add(paragraph, index)
    }

    private mutating func takeSceneTitle(_ draft: DraftParagraph, _ index: Int) {
        let section = currentSection()
        let words = draft.block.plain
        sections[section].scenes[sections[section].scenes.count - 1].title =
            manuscript.isOurs ? words : words.trimmingCharacters(in: .whitespaces)
        let others = draft.block.inlines.filter { !$0.isText }
        guard !others.isEmpty else { return }
        report.add(.titleElements, count: others.count, at: .init(paragraph: index), text: words)
        var paragraph = DraftParagraph()
        paragraph.block.inlines = others
        add(paragraph, index)
    }

    private mutating func addNote(_ words: String) {
        let section = currentSection()
        let text = words.replacingOccurrences(of: "\u{2028}", with: "\n")
        func joined(_ old: String) -> String { old.isEmpty ? text : old + "\n" + text }
        if let scene = sections[section].scenes.indices.last {
            sections[section].scenes[scene].note = joined(sections[section].scenes[scene].note)
        } else {
            sections[section].note = joined(sections[section].note)
        }
    }

    private mutating func add(_ draft: DraftParagraph, _ index: Int) {
        let section = currentSection()
        var block = draft.block
        switch draft.role {
        case .heading(let level):
            block.kind = .heading
            block.level = max(1, level - sections[section].level)
        case .title:
            block.kind = .heading
            block.level = 1
        default: break
        }
        let holdsScenes = sections[section].zone == .body && sections[section].role != .part && rules.usesScenes
        if sections[section].scenes.isEmpty, holdsScenes, !sections[section].isMarked { beginScene() }
        if let scene = sections[section].scenes.indices.last {
            sections[section].scenes[scene].blocks.append((index, block))
        } else {
            sections[section].opening.append((index, block))
        }
    }

    /// Blank lines around titles and breaks were only there to make room.
    private mutating func trim() {
        func trimmed(_ blocks: inout [(paragraph: Int, block: DraftBlock)], _ report: inout WordReport) {
            while let last = blocks.last, last.block.isBlank {
                report.add(.blankLines, at: .init(paragraph: last.paragraph))
                blocks.removeLast()
            }
            let start = blocks.firstIndex { !$0.block.isBlank } ?? 0
            for blank in blocks[..<start] { report.add(.blankLines, at: .init(paragraph: blank.paragraph)) }
            blocks.removeFirst(start)
        }
        for section in sections.indices {
            trimmed(&sections[section].opening, &report)
            for scene in sections[section].scenes.indices { trimmed(&sections[section].scenes[scene].blocks, &report) }
            sections[section].scenes.removeAll(where: \.isEmpty)
        }
    }

    // MARK: Filling

    private mutating func fill(
        _ id: SectionID, with section: OpenSection, in project: inout Project, _ blocks: inout [Int: BlockID],
        _ ids: inout IdentityMaker
    ) throws {
        guard var header = project.sections[id]?.header else { return }
        header.note = ExactString(section.note)
        let everything = section.opening.map(\.block) + section.scenes.flatMap { $0.blocks.map(\.block) }
        if let main = DraftBlock.mainLanguage(everything), main != project.language { header.language = main }
        if everything.isEmpty, section.scenes.isEmpty {
            // Nothing written yet. It keeps the shape the form gives a new section.
            try project.updateSection(id) { $0 = header }
            return
        }
        let language = header.language ?? project.language
        func made(_ drafts: [(paragraph: Int, block: DraftBlock)]) -> [TextBlock] {
            drafts.map { paragraph, draft in
                let block = draft.made(within: language, &ids)
                blocks[paragraph] = blocks[paragraph] ?? block.id
                return block
            }
        }
        let opening = made(section.opening)
        let scenes = section.scenes.map { scene in
            ProjectScene(
                id: ids.make(), title: ExactString(scene.title), note: ExactString(scene.note), blocks: made(scene.blocks)
            )
        }
        for (scene, draft) in zip(scenes, section.scenes) { placesOfScenes[scene.id] = draft.place }
        try project.setSection(ProjectSection(header: header, opening: opening, scenes: scenes))
    }
}

extension DraftBlock {
    static func mainLanguage(_ blocks: [DraftBlock]) -> LanguageTag? {
        var letters: [LanguageTag: Int] = [:]
        var all = 0
        for block in blocks {
            for case .text(let run) in block.inlines {
                all += run.text.utf16.count
                if let language = run.language { letters[language, default: 0] += run.text.utf16.count }
            }
        }
        return letters.first { $0.value * 2 > all }?.key
    }

    /// Names a language only where it differs from what is around it.
    /// - Parameter outer: nil if nothing is known of what is around it.
    func made(within outer: LanguageTag?, _ ids: inout IdentityMaker) -> TextBlock {
        let own = Self.mainLanguage([self]) ?? (plain.isEmpty ? language : nil) ?? outer
        var header = BlockHeader(id: ids.make(), kind: kind, level: level)
        if own != outer { header.language = own }
        var inlines: [Inline] = []
        for inline in self.inlines {
            switch inline {
            case .text(let run):
                var marks = Marks(styles: run.styles, link: run.link.map { ExactString($0) })
                if let language = run.language, language != own { marks.language = language }
                inlines.append(.text(ExactString(run.text), marks))
            case .note(let blocks):
                let content = blocks.map { $0.made(within: own, &ids) }
                inlines.append(.footnote(Footnote(id: ids.make(), content: content)))
            case .picture(let picture):
                let caption = picture.caption.map { $0.made(within: own, &ids) }
                inlines.append(.picture(Picture(
                    id: ids.make(), asset: picture.asset, placement: picture.placement,
                    alternativeText: ExactString(picture.alternativeText), caption: caption
                )))
            }
        }
        return TextBlock(header: header, inlines: inlines)
    }
}

extension WordStructure.Reason {
    /// The paragraph itself is the break, and has no words of its own to keep.
    fileprivate var isSign: Bool {
        switch self {
        case .ornament, .rule, .blankLine: true
        case .heading, .wording, .newPage, .sceneHeading, .marked: false
        }
    }
}
