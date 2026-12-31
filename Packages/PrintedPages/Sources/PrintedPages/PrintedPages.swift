import CoreText
import Foundation
import ProjectModel

/// A project as pages. Paper, PDF and the screen all draw these, so what is seen is what is printed.
///
/// The same project and design give the same pages every time, on every Mac that has the font.
public struct PrintedPages: Sendable {
    public let design: PageDesign
    public let title: String, author: String
    let language: LanguageTag
    /// Every paragraph, title and sign on the pages.
    public private(set) var texts: [SetText] = []
    public private(set) var pages: [PrintedPage] = []
    /// Where the pictures are read from, once for their size and again for each page that is drawn.
    let pictures: PictureReader
    /// What the pages don't show.
    public private(set) var report = PageReport()
    /// What the right pages of a chapter say at their top, and where the chapters begin.
    public private(set) var chapters: [Chapter] = []
    /// The font the pages were set in, with its version.
    public let font: String

    public struct Chapter: Hashable, Sendable {
        public let section: SectionID
        public let name: String
        /// Which of `pages`.
        public let page: Int
        /// 0 for a part and for a chapter outside of one.
        public let depth: Int
    }

    /// Lays out everything that has its place in the book. From outside, `PageMaker` does it.
    package init(_ project: Project, design: PageDesign, pictures: @escaping PictureReader) throws {
        let fonts = Fonts(design)
        self.design = design
        self.pictures = pictures
        sizes = PictureSizes(pictures)
        title = Self.line(project.title.string)
        author = Self.line(project.author.string)
        language = project.language
        font = fonts.used
        if fonts.isMissing { report.add(.missingFont, design.font) }
        if [.screenplayPages, .stagePlayPages].contains(ProjectForm.named(project.form).pageLayout) { report.add(.scripts) }

        if !project.outline[.front].contains(where: { project.sections[$0.section]?.header.role == .titlePage }) { addTitles(fonts) }
        let numbers = project.sectionNumbers
        for zone in [OutlineZone.front, .body, .back] {
            if zone == .body { startsRight = true }
            for node in project.outline[zone] { try add(node, 0, project, numbers, fonts) }
        }
        report.add(.unplacedSections, count: project.outline.sections(in: .unplaced).count)
    }

    /// Everything the author wrote that stands on a page, in the order it is read.
    public func words(on page: PrintedPage) -> String {
        page.lines.map { texts[$0.text].authorsWords($0.range) }.joined(separator: "\n")
    }

    private static func line(_ words: String) -> String { words.split(whereSeparator: \.isNewline).joined(separator: " ") }

    // MARK: Pages

    private mutating func addPages(_ rows: [Paginator.Row], notes: [[SetLine]], _ first: PrintedPage.Kind, _ section: SectionID?, isNumbered: Bool) {
        let paginator = Paginator(
            height: design.textHeight, leading: design.leading, noteLeading: design.leading * design.noteScale, noteGap: design.leading
        )
        let all = paginator.pages(rows, notes: notes)
        // A chapter that was one picture, which is gone.
        if all.isEmpty { return }
        // The back of a page with only a few words stays empty, and the text of a book begins on the right.
        if design.isBound, first == .display || startsRight, !pages.count.isMultiple(of: 2) {
            pages.append(PrintedPage(kind: .blank, section: nil, isRight: false))
            numbered += 1
        }
        startsRight = first == .display
        for (index, made) in all.enumerated() {
            let kind: PrintedPage.Kind = made.isPlate ? .picture : index == 0 || first == .display ? first : .running
            var page = PrintedPage(kind: kind, section: section, isRight: !design.isBound || pages.count.isMultiple(of: 2))
            // Sheets get mixed up, so every one of a manuscript has its number. A book leaves such pages alone.
            page.number = isNumbered && !(design.isBound && [.display, .picture].contains(kind)) ? numbered + 1 : nil
            // The pages of a book are counted from its first one, the sheets of a manuscript from the first one with text.
            if isNumbered || design.isBound { numbered += 1 }
            page.lines = made.lines + made.notes
            page.notesStart = made.notes.isEmpty ? nil : made.lines.count
            page.noteRule = made.rule.map { $0 + design.margins.top }
            page.pictures = made.pictures
            for line in page.lines.indices { page.lines[line].y += design.margins.top }
            for picture in page.pictures.indices { page.pictures[picture].y += design.margins.top }
            pages.append(page)
        }
    }
    private var numbered = 0
    /// Whether the next section begins on the right.
    private var startsRight = false
    private var sizes: PictureSizes
    /// Footnotes are counted through the whole book, as on the writing page and in Word files.
    private var noteCount = 0

    private mutating func addTitles(_ fonts: Fonts) {
        if title.isEmpty, author.isEmpty { return }
        var composer = Composer(design, language, fonts, sizes, texts, report)
        composer.drop(design.displayDrop)
        composer.add(plain: title, design.openingTitle, language, nil)
        composer.drop(1)
        var name = design.openingTitle
        name.scale = 1
        composer.add(plain: author, name, language, nil)
        (texts, report) = (composer.texts, composer.report)
        addPages(composer.rows, notes: [], .display, nil, isNumbered: false)
    }

    private mutating func add(_ node: OutlineNode, _ depth: Int, _ project: Project, _ numbers: [SectionID: Int], _ fonts: Fonts) throws {
        try Task.checkCancellation()
        if let section = project.sections[node.section] {
            // Core Text leaves a lot behind, and a book has many chapters.
            try autoreleasepool { try add(section, project, numbers[node.section], depth, fonts) }
        } else {
            report.add(.missingSections)
        }
        for child in node.children { try add(child, depth + 1, project, numbers, fonts) }
    }

    private mutating func add(_ section: ProjectSection, _ project: Project, _ number: Int?, _ depth: Int, _ fonts: Fonts) throws {
        let header = section.header, language = header.language ?? project.language, written = section.scenes.filter { !$0.isUnwritten }
        // A single empty paragraph only holds the place of text to come.
        let opening = section.opening.count == 1 && section.opening[0].length == 0 ? [] : section.opening
        let title = header.title.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty || !opening.isEmpty || !written.isEmpty else { return report.add(.emptySections) }
        report.add(.sceneTitles, count: written.count { !$0.title.isEmpty })

        let isTitlePage = header.role == .titlePage, isEmpty = opening.isEmpty && written.isEmpty
        let isDisplay = isTitlePage || [.dedication, .epigraph].contains(header.role) || [.part, .act].contains(header.role) && isEmpty
        let name = header.role.lineAboveTitle(title, number: number, language: language)
        // Handed over and back, not copied: a book has many paragraphs.
        var composer = Composer(design, language, fonts, sizes, texts, report)
        texts = []
        composer.isCentred = isTitlePage || header.role == .dedication
        if header.role == .epigraph { composer.usual = design.looks[.epigraph] }
        composer.section = section.id
        composer.notesBefore = noteCount
        noteCount += section.noteCount
        if isDisplay { composer.drop(design.displayDrop) }
        if let name { composer.add(name: name, language) }
        composer.add(title: title, language)
        if name != nil || !title.isEmpty { composer.endOpening() }
        try composer.add(opening, language)
        for (index, scene) in written.enumerated() {
            if index > 0 { composer.addSceneBreak() }
            try composer.add(scene.blocks, language)
        }
        (texts, report, sizes) = (composer.texts, composer.report, composer.sizes)
        let before = pages.count
        addPages(composer.rows, notes: composer.notes, isDisplay ? .display : .opening, section.id, isNumbered: !isTitlePage)
        guard let start = pages[before...].firstIndex(where: { $0.kind != .blank }) else { return }
        chapters.append(Chapter(section: section.id, name: title.isEmpty ? name ?? "" : Self.line(title), page: start, depth: depth))
    }
}
