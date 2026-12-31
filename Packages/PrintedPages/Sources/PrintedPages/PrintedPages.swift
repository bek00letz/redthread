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
    private let form: ProjectForm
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
        let contents = BookContents(project, report: &report)
        (title, author) = (contents.title, contents.author)
        language = project.language
        font = fonts.used
        if fonts.isMissing { report.add(.missingFont, design.font) }
        form = ProjectForm.named(project.form)

        if contents.needsTitlePage { addTitles(fonts) }
        for zone in [OutlineZone.front, .body, .back] {
            if zone == .body { startsRight = true }
            for section in contents.sections where section.zone == zone {
                try Task.checkCancellation()
                // Core Text leaves a lot behind, and a book has many chapters.
                try autoreleasepool { try add(section, fonts) }
            }
        }
    }

    /// Everything the author wrote that stands on a page, in the order it is read.
    public func words(on page: PrintedPage) -> String {
        page.lines.map { texts[$0.text].authorsWords($0.range) }.joined(separator: "\n")
    }

    // MARK: Pages

    private mutating func addPages(_ composer: Composer, _ first: PrintedPage.Kind, _ section: SectionID?, isNumbered: Bool) {
        let paginator = Paginator(
            height: design.textHeight, leading: design.leading, noteLeading: design.leading * design.noteScale, noteGap: design.leading
        )
        let all = paginator.pages(composer.rows, notes: composer.notes, speeches: composer.speeches, paragraphs: composer.paragraphs)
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
            if design.furniture == .script(numbersFirst: false), page.number == 1 { page.number = nil }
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
        var composer = Composer(design, form, language, fonts, sizes, texts, report)
        composer.drop(design.displayDrop)
        composer.add(plain: title, design.openingTitle, language, nil)
        composer.drop(1)
        var name = design.openingTitle
        name.scale = 1
        composer.add(plain: author, name, language, nil)
        (texts, report) = (composer.texts, composer.report)
        addPages(composer, .display, nil, isNumbered: false)
    }

    private mutating func add(_ section: BookSection, _ fonts: Fonts) throws {
        let language = section.language
        // Handed over and back, not copied: a book has many paragraphs.
        var composer = Composer(design, form, language, fonts, sizes, texts, report)
        texts = []
        (composer.rules.isCentred, composer.rules.usual) = (section.isCentred, section.usualKind)
        composer.section = section.id
        composer.notesBefore = noteCount
        noteCount += section.noteCount
        if section.isDisplay { composer.drop(design.displayDrop) }
        if let name = section.name { composer.add(name: name, language) }
        composer.add(title: section.title, language)
        if section.name != nil || !section.title.isEmpty { composer.endOpening() }
        try composer.add(section.opening, language)
        for (index, scene) in section.scenes.enumerated() {
            if index > 0 { composer.addSceneBreak() }
            if let name = section.sceneNames[index] { composer.add(sceneName: name, language) }
            try composer.add(scene.blocks, language)
        }
        (texts, report, sizes) = (composer.texts, composer.report, composer.sizes)
        let before = pages.count
        addPages(composer, section.isDisplay ? .display : .opening, section.id, isNumbered: !section.isTitlePage)
        guard let start = pages[before...].firstIndex(where: { $0.kind != .blank }) else { return }
        chapters.append(Chapter(section: section.id, name: section.nameInContents, page: start, depth: section.depth))
    }
}
