import Foundation
import ProjectFile
import ProjectModel

/// A Word file that was read, before anything is made of it.
///
/// Bringing one in takes three steps, so the author sees everything before a project exists:
/// 1. `read` the file. The file itself is only ever read.
/// 2. Ask for a `structure`, show it with its reasons, and let the author correct it.
/// 3. `makeProject` with the structure they agreed to.
public struct WordManuscript: Sendable {
    /// One paragraph as the author would recognise it.
    public struct Paragraph: Hashable, Sendable {
        public let text: String
        public let isBlank: Bool
        /// The style it had in Word, by the name the author sees there.
        public let style: String
    }

    public let paragraphs: [Paragraph]
    /// From the title in the text, or else from what the file says about itself.
    public let title: String?
    /// Whoever the file names as its author. Often only the name of the person who owned the Mac, so ask.
    public let author: String?
    /// The title as it stands in the text itself, or as a file made here states it. What other files say about
    /// themselves is often left over from another document, so `title` may be nothing the author knows.
    public let ownTitle: String?
    /// The author, where the file is sure to mean them: it was made here, or their name stands on its title page.
    public let ownAuthor: String?
    /// What it is a manuscript of. A Word file says nothing about that.
    public let form: FormID
    /// The language most of it is written in.
    public let language: LanguageTag
    public internal(set) var report: WordReport
    /// Every picture in it, byte for byte.
    public let pictures: [AssetName: Data]

    let drafts: [DraftParagraph]
    let isOurs: Bool
    let namesSceneBreaks: Bool
    /// What a file says itself about its sections and scenes. Nil where they have to be found.
    let statedStructure: WordStructure?

    public static func read(from file: URL) throws -> WordManuscript {
        guard let facts = try? file.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey]) else {
            throw WordFileError.unreadable
        }
        // These say nothing inside that would tell what they are.
        switch file.pathExtension.lowercased() {
        case "gdoc": throw WordFileError.notWord(.googleDocs)
        case "scriv" where facts.isDirectory == true: throw WordFileError.notWord(.scrivener)
        // Older Pages documents are folders.
        case "pages" where facts.isDirectory == true: throw WordFileError.notWord(.pages)
        case "rtfd" where facts.isDirectory == true: throw WordFileError.notWord(.richText)
        default: if facts.isDirectory == true { throw WordFileError.notWord(.unknown) }
        }
        if (facts.fileSize ?? 0) > ReadingLimits.standard.fileBytes { throw WordFileError.tooLarge }
        guard let data = try? Data(contentsOf: file) else { throw WordFileError.unreadable }
        return try read(data)
    }

    public static func read(_ data: Data) throws -> WordManuscript { try read(data, limits: .standard) }

    static func read(_ data: Data, limits: ReadingLimits, for purpose: BodyReader.Purpose = .book) throws -> WordManuscript {
        try onThreadOfItsOwn { try readHere(data, limits, purpose) }
    }

    private static func readHere(_ data: Data, _ limits: ReadingLimits, _ purpose: BodyReader.Purpose) throws -> WordManuscript {
        let archive = try WordArchive(data, limits: limits)
        let main = archive.mainPart
        let links = try archive.links(of: main)
        func part(_ type: String) -> String? {
            links.values.first { $0.type == type && !$0.isExternal }.map { WordArchive.resolve($0.target, from: main) }
        }
        func xml(_ type: String) throws -> XMLNode? { try part(type).flatMap { try archive.xml($0) } }

        let style = try xml("styles"), first = style.map { StyleSheet($0) } ?? StyleSheet()
        // Only a description, so a book is never refused because of it.
        let about = try? archive.links(of: "").values.first { $0.type == "core-properties" && !$0.isExternal }
            .flatMap { try archive.xml(WordArchive.resolve($0.target, from: "")) }
        let language = first.isOurs ? about?.first("dc:language")?.text : nil
        let footnotes = try xml("footnotes"), endnotes = try xml("endnotes"), comments = try xml("comments")
        func read(_ styles: StyleSheet) throws -> (BodyReader, XMLNode) {
            let reader = BodyReader(
                archive: archive, styles: styles,
                notes: footnotes, endnotes: endnotes, comments: comments,
                noteLinks: try part("footnotes").map { try archive.links(of: $0) } ?? [:],
                endnoteLinks: try part("endnotes").map { try archive.links(of: $0) } ?? [:],
                purpose: purpose
            )
            if let language, !language.isEmpty { reader.setBookLanguage(LanguageTag(name: ExactString(language))) }
            let root = try archive.xml(main, streaming: "w:body") { node in
                // The author may have thought better of a very long file.
                try stopIfCancelled()
                try reader.readTop(node, links: links)
            }
            guard let root, root.name == "w:document" else { throw WordFileError.damaged }
            return (reader, root)
        }
        var (styles, (reader, root)) = (first, try read(first))
        // Only then is it read again.
        if !first.isOurs, let style, case let levels = TextLevels.found(in: reader.body.paragraphs), !levels.isEmpty {
            styles = StyleSheet(style, ignoring: levels)
            (reader, root) = try read(styles)
        }

        var margins: [XMLNode] = []
        for link in links.values.sorted(by: { $0.target < $1.target })
        where (link.type == "header" || link.type == "footer") && !link.isExternal {
            if let node = try archive.xml(WordArchive.resolve(link.target, from: main)) { margins.append(node) }
        }
        reader.finish(margins: margins)
        reader.settle(root)
        if archive.holdsMacros { reader.addMacros() }
        if let about { reader.readDetails(about) }
        reader.readOtherParts()

        return WordManuscript(reader: reader, styles: styles, about: about)
    }

    private init(reader: BodyReader, styles: StyleSheet, about: XMLNode?) {
        func stated(_ name: String) -> String? {
            about?.first(name).map(\.text).flatMap { $0.isEmpty ? nil : $0 }
        }
        drafts = reader.body.paragraphs
        isOurs = styles.isOurs
        namesSceneBreaks = styles.namesSceneBreaks
        pictures = reader.pictures
        paragraphs = drafts.map { Paragraph(text: $0.block.plain, isBlank: $0.isBlank, style: $0.styleName) }
        author = stated("dc:creator")
        ownAuthor = isOurs ? author : nil
        form = .novel
        statedStructure = nil

        let shown = drafts.first { $0.role == .title && !$0.isBlank && !$0.marks.contains(.titles) }?.block.plain
        title = isOurs ? stated("dc:title") : shown ?? stated("dc:title")
        ownTitle = isOurs ? stated("dc:title") : shown
        let main = WordManuscript.mainLanguage(
            reader.body.paragraphs, stated: styles.isOurs ? stated("dc:language") : nil, usual: styles.defaults.language
        )
        language = main

        var report = reader.report
        for (index, draft) in reader.body.paragraphs.enumerated() where draft.block.speaksAnother(than: main) {
            report.add(.languages, at: WordReport.Place(paragraph: index))
        }
        let beginnings = paragraphs
        report.describePlaces { WordManuscript.beginning(of: $0, in: beginnings) }
        self.report = report
    }

    /// From a file that has only text in it, and says itself what each line is.
    init(drafts: [DraftParagraph], title: String?, author: String?, language: LanguageTag, form: FormID, report: WordReport, structure: WordStructure) {
        self.drafts = drafts
        isOurs = false
        namesSceneBreaks = true
        pictures = [:]
        paragraphs = drafts.map { Paragraph(text: $0.block.plain, isBlank: $0.isBlank, style: $0.styleName) }
        (self.title, ownTitle) = (title, title)
        (self.author, ownAuthor) = (author, author)
        self.language = language
        self.form = form
        statedStructure = structure
        let beginnings = paragraphs
        var report = report
        report.describePlaces { WordManuscript.beginning(of: $0, in: beginnings) }
        self.report = report
    }

    static func beginning(of number: Int, in paragraphs: [Paragraph]) -> String {
        guard paragraphs.indices.contains(number) else { return "" }
        let plain = paragraphs[number].text.replacingOccurrences(of: "\u{2028}", with: " ").trimmingCharacters(in: .whitespaces)
        guard plain.count > 60 else { return plain }
        let cut = plain.prefix(60)
        // At a word, where there is one.
        let end = cut.lastIndex(of: " ") ?? cut.endIndex
        return cut[..<end] + "…"
    }

    /// The language of most letters. A file made here says it outright.
    private static func mainLanguage(_ drafts: [DraftParagraph], stated: String?, usual: String?) -> LanguageTag {
        if let stated { return LanguageTag(name: ExactString(stated)) }
        var letters: [LanguageTag: Int] = [:]
        for draft in drafts {
            for case .text(let run) in draft.block.inlines {
                if let language = run.language { letters[language, default: 0] += run.text.utf16.count }
            }
        }
        let most = letters.max { ($0.value, $1.key.name.string) < ($1.value, $0.key.name.string) }?.key
        return most ?? usual.flatMap(LanguageName.inProject) ?? "en"
    }
}

extension DraftBlock {
    fileprivate func speaksAnother(than language: LanguageTag) -> Bool {
        inlines.contains { inline in
            switch inline {
            case .text(let run): run.language != nil && run.language != language
            case .note(let blocks): blocks.contains { $0.speaksAnother(than: language) }
            case .picture(let picture): picture.caption.contains { $0.speaksAnother(than: language) }
            }
        }
    }
}
