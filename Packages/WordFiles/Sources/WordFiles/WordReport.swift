import Foundation
import ProjectFile
import ProjectModel

/// What came across, what changed on the way, and what did not come at all. Used in both directions.
///
/// Every line has a count and a plain sentence, and its items say where each one was. Words that could not be
/// brought across are in the items, so the author can always reach them.
public struct WordReport: Hashable, Sendable, Codable {
    public enum Outcome: Int, Hashable, Sendable, Codable, CaseIterable { case leftOut, changed, kept }

    /// Where something was: the paragraph it was in or came after, counted from the start of the text.
    public struct Place: Hashable, Sendable, Codable {
        public var paragraph: Int
        /// How that paragraph begins, so it can be recognised.
        public var near: String
        public var isInNote: Bool

        public init(paragraph: Int, near: String = "", isInNote: Bool = false) {
            self.paragraph = paragraph
            self.near = near
            self.isInNote = isInNote
        }
    }

    public struct Item: Hashable, Sendable, Codable {
        /// Nil when it belongs to no particular place, such as a page header.
        public var place: Place?
        /// The words themselves, or what is known about the thing.
        public var text: String

        public init(place: Place? = nil, text: String = "") {
            self.place = place
            self.text = text
        }
    }

    public struct Line: Hashable, Sendable, Codable, Identifiable {
        public var subject: Subject
        public var count: Int
        public var items: [Item]

        public var id: Subject { subject }
        public var outcome: Outcome { subject.outcome }
        /// Can be shown as it is.
        public var sentence: String {
            let words = subject.words
            return count == 1 ? words.one : words.many.replacingOccurrences(of: "#", with: count.formatted(.number))
        }
    }

    public private(set) var lines: [Line] = []

    public init() {}

    /// Losses first, then changes, then what was kept.
    public func lines(_ outcome: Outcome) -> [Line] { lines.filter { $0.outcome == outcome } }
    public subscript(subject: Subject) -> Line? { lines.first { $0.subject == subject } }
    public func count(_ subject: Subject) -> Int { self[subject]?.count ?? 0 }
    public var hasLosses: Bool { lines.contains { $0.outcome == .leftOut } }

    mutating func add(_ subject: Subject, count: Int = 1, at place: Place? = nil, text: String = "") {
        add(subject, count: count, items: place == nil && text.isEmpty ? [] : [Item(place: place, text: text)])
    }

    mutating func add(_ subject: Subject, count: Int, items: [Item]) {
        guard count > 0 else { return }
        if let index = lines.firstIndex(where: { $0.subject == subject }) {
            lines[index].count += count
            lines[index].items += items
        } else {
            lines.append(Line(subject: subject, count: count, items: items))
            lines.sort { ($0.outcome.rawValue, $0.subject.order) < ($1.outcome.rawValue, $1.subject.order) }
        }
    }

    /// The file of a picture, or a line about why there is none. The one place that tells what was removed on purpose from
    /// what was lost, for everything that takes pictures somewhere else.
    mutating func file(of name: AssetName, from picture: (AssetName) throws -> Data) -> Data? {
        do { return try picture(name) } catch PackageError.pictureWasRemoved {
            add(.removedPictures, text: name.description)
        } catch {
            add(.missingPictures, text: name.description)
        }
        return nil
    }

    /// The file of a picture was found after all.
    mutating func found(_ name: AssetName) {
        for index in lines.indices where [.missingPictures, .removedPictures].contains(lines[index].subject) {
            let before = lines[index].items.count
            lines[index].items.removeAll { $0.text == name.description }
            lines[index].count -= before - lines[index].items.count
        }
        lines.removeAll { $0.count == 0 }
    }

    mutating func updateLast(_ subject: Subject, _ change: (inout Item) -> Void) {
        guard let index = lines.firstIndex(where: { $0.subject == subject }),
              let last = lines[index].items.indices.last else { return }
        change(&lines[index].items[last])
    }

    /// For whoever has no use for it.
    public mutating func forget(_ subject: Subject) { lines.removeAll { $0.subject == subject } }

    mutating func add(_ other: WordReport) {
        for line in other.lines {
            add(line.subject, count: line.count)
            if let index = lines.firstIndex(where: { $0.subject == line.subject }) { lines[index].items += line.items }
        }
    }

    /// Takes over what was found in a file inside this one, whose text now begins at this paragraph.
    mutating func add(_ other: WordReport, from start: Int) {
        var moved = other
        for line in moved.lines.indices {
            for item in moved.lines[line].items.indices { moved.lines[line].items[item].place?.paragraph += start }
        }
        add(moved)
    }

    /// Fills in how each paragraph begins, once all of them are known.
    mutating func describePlaces(_ beginning: (Int) -> String) {
        var known: [Int: String] = [:]
        for line in lines.indices {
            for item in lines[line].items.indices {
                guard let number = lines[line].items[item].place?.paragraph else { continue }
                let words = known[number] ?? beginning(number)
                known[number] = words
                lines[line].items[item].place?.near = words
            }
        }
    }
}

extension WordReport {
    /// Everything a report can speak of. In the order it is shown.
    public enum Subject: String, Hashable, Sendable, Codable, CaseIterable {
        // Left out when a Word file comes in.
        case tables, textBoxes, comments, equations, deletedText, hiddenText, unusedNotes, repeatedNotes
        case headersAndFooters, tableOfContents, linkedPictures, unreadablePictures, picturesInside, drawings
        case embeddedObjects, fieldChoices, documentDetails
        case placeholders, readingAids, unknownSymbols, macros, unrecognised
        // Left out by Pages, when it made a Word copy.
        case leftOutBefore, moviesAndSounds
        // Left out when a file of plain text comes in, such as a Fountain file.
        case brokenLetters
        // Left out when a Fountain file comes in.
        case scriptNotes, setAside, synopses, scriptSections, sceneNumbers
        // Left out when a Word file is made.
        case unplacedSections, unwrittenScenes, emptySections, sceneTitles, privateNotes, privateDecisions
        case storyRecord, removedPictures, missingPictures, unknownElements, unknownStyles, controlCharacters
        // Left out when a Fountain file is made.
        case footnotesWithoutPlace, picturesWithoutPlace
        // Changed when a Word file comes in.
        case trackedInsertions, trackedMoves, trackedFormatting, endnotes, noteMarks, fields, internalLinks
        case pictureLinks, croppedPictures, listNumbers, headingNumbers, highlights, colours, capitals, alignment
        case indentedQuotes, dropCaps, symbols, titleFormatting, titleElements, pageBreaks, blankLines, brokenLines, appearance
        case insertedFiles
        // Changed when a Fountain file comes in.
        case dualDialogue, lyrics
        // Changed when a file of plain text comes in.
        case guessedLetters
        // Nothing changed, but nobody can say so.
        case notCompared
        // Changed when a Word file is made.
        case nestedNotes, convertedPictures, pictureDetails, clashingStyles, textKinds, headingLevels
        // Changed when a Fountain file is made.
        case looksWithoutPlace, linesWithoutName
        // Kept.
        case sections, sceneBreaks, paragraphs, headings, emphasis, otherMarks, quotes, lineBreaks, notes, pictures, captions
        case alternativeText, links, languages, rightToLeft

        var order: Int { Subject.allCases.firstIndex(of: self) ?? 0 }

        public var outcome: Outcome {
            switch self {
            case .tables, .textBoxes, .comments, .equations, .deletedText, .hiddenText, .unusedNotes, .repeatedNotes,
                 .headersAndFooters, .tableOfContents, .linkedPictures, .unreadablePictures, .picturesInside, .drawings,
                 .embeddedObjects, .fieldChoices, .documentDetails, .placeholders, .readingAids, .unknownSymbols, .macros, .unrecognised,
                 .leftOutBefore, .moviesAndSounds, .brokenLetters, .scriptNotes, .setAside, .synopses, .scriptSections, .sceneNumbers,
                 .footnotesWithoutPlace, .picturesWithoutPlace, .unplacedSections, .unwrittenScenes, .emptySections, .sceneTitles, .privateNotes, .privateDecisions,
                 .storyRecord, .removedPictures, .missingPictures, .unknownElements, .unknownStyles, .controlCharacters:
                .leftOut
            case .trackedInsertions, .trackedMoves, .trackedFormatting, .endnotes, .noteMarks, .fields,
                 .internalLinks, .pictureLinks, .croppedPictures, .listNumbers, .headingNumbers, .highlights,
                 .colours, .capitals, .alignment, .indentedQuotes, .dropCaps, .symbols, .titleFormatting,
                 .titleElements, .pageBreaks, .blankLines, .brokenLines, .appearance, .insertedFiles, .notCompared, .nestedNotes, .convertedPictures,
                 .pictureDetails, .clashingStyles, .textKinds, .headingLevels, .dualDialogue, .lyrics, .guessedLetters, .looksWithoutPlace, .linesWithoutName:
                .changed
            case .sections, .sceneBreaks, .paragraphs, .headings, .emphasis, .otherMarks, .quotes, .lineBreaks, .notes, .pictures, .captions,
                 .alternativeText, .links, .languages, .rightToLeft:
                .kept
            }
        }

        /// For one, and for many with # standing for the number.
        var words: (one: String, many: String) {
            switch self {
            case .tables: ("1 table was left out. Its text is kept here.", "# tables were left out. Their text is kept here.")
            case .textBoxes: ("1 text box was left out. Its text is kept here.", "# text boxes were left out. Their text is kept here.")
            case .comments: ("1 comment was left out. Its text is kept here.", "# comments were left out. Their text is kept here.")
            case .equations: ("1 equation was left out. Its text is kept here.", "# equations were left out. Their text is kept here.")
            case .deletedText: ("1 tracked deletion was accepted. The deleted text is kept here.", "# tracked deletions were accepted. The deleted text is kept here.")
            case .hiddenText: ("1 piece of hidden text was left out. It is kept here.", "# pieces of hidden text were left out. They are kept here.")
            case .unusedNotes: ("1 note had no number in the text and was left out. Its text is kept here.", "# notes had no number in the text and were left out. Their text is kept here.")
            case .repeatedNotes: ("1 note was used in more than one place. It stays at the first.", "# notes were used in more than one place. They stay at the first.")
            case .headersAndFooters: ("1 page header or footer was left out. Its text is kept here.", "# page headers and footers were left out. Their text is kept here.")
            case .tableOfContents: ("The table of contents was left out. Its text is kept here.", "# tables of contents were left out. Their text is kept here.")
            case .linkedPictures: ("1 picture was not inside the document, only linked to. It was left out and nothing was downloaded.", "# pictures were not inside the document, only linked to. They were left out and nothing was downloaded.")
            case .unreadablePictures: ("1 picture could not be read and was left out.", "# pictures could not be read and were left out.")
            case .picturesInside: ("1 picture inside a table, text box or note above was left out with it.", "# pictures inside tables, text boxes or notes above were left out with them.")
            case .drawings: ("1 drawing, shape or chart was left out. Any text in it is kept here.", "# drawings, shapes or charts were left out. Any text in them is kept here.")
            case .embeddedObjects: ("1 object from another app was left out.", "# objects from other apps were left out.")
            case .fieldChoices: ("The other choices of 1 drop-down field were left out. They are kept here.", "The other choices of # drop-down fields were left out. They are kept here.")
            case .documentDetails: ("1 detail about the document, such as its keywords, was left out. It is kept here.", "# details about the document, such as its keywords, were left out. They are kept here.")
            case .placeholders: ("1 empty form field was left out.", "# empty form fields were left out.")
            case .readingAids: ("1 reading aid above the text was left out. It is kept here.", "# reading aids above the text were left out. They are kept here.")
            case .unknownSymbols: ("1 symbol from a special font could not be read.", "# symbols from special fonts could not be read.")
            case .macros: ("The document contains macros. They were left out and never run.", "The document contains macros. They were left out and never run.")
            case .unrecognised: ("1 thing was not recognised and was left out. Any text in it is kept here.", "# things were not recognised and were left out. Any text in them is kept here.")
            case .leftOutBefore: ("1 passage is missing from the Word copy that Pages made. It is kept here.", "# passages are missing from the Word copy that Pages made. They are kept here.")
            case .moviesAndSounds: ("1 movie or sound was left out. It is still in the Pages document.", "# movies or sounds were left out. They are still in the Pages document.")
            case .brokenLetters: ("1 letter in the file is damaged and could not be read. In its place stands �.", "# letters in the file are damaged and could not be read. In their place stands �.")
            case .scriptNotes: ("1 note was left out. Its text is kept here.", "# notes were left out. Their text is kept here.")
            case .setAside: ("1 passage set aside in the file was left out. It is kept here.", "# passages set aside in the file were left out. They are kept here.")
            case .synopses: ("1 synopsis was left out. It is kept here.", "# synopses were left out. They are kept here.")
            case .scriptSections: ("1 section heading, which is never printed, was left out. It is kept here.", "# section headings, which are never printed, were left out. They are kept here.")
            case .sceneNumbers: ("1 scene number was left out. It is kept here.", "# scene numbers were left out. They are kept here.")
            case .footnotesWithoutPlace: ("1 footnote was left out. Fountain files have no place for it.", "# footnotes were left out. Fountain files have no place for them.")
            case .picturesWithoutPlace: ("1 picture was left out. Fountain files have no place for it.", "# pictures were left out. Fountain files have no place for them.")
            case .unplacedSections: ("1 section under Not placed was left out.", "# sections under Not placed were left out.")
            case .unwrittenScenes: ("1 scene without text was left out.", "# scenes without text were left out.")
            case .emptySections: ("1 section without a title or text was left out.", "# sections without a title or text were left out.")
            case .sceneTitles: ("1 scene title was left out.", "# scene titles were left out.")
            case .privateNotes: ("1 private note was left out.", "# private notes were left out.")
            case .privateDecisions: ("1 decision was left out.", "# decisions were left out.")
            case .storyRecord: ("The story record was left out.", "The story record was left out, with # people, places and questions.")
            case .removedPictures: ("1 picture was removed from the project earlier, so it was left out. Its caption is there.", "# pictures were removed from the project earlier, so they were left out. Their captions are there.")
            case .missingPictures: ("The file of 1 picture is missing, so it was left out.", "The files of # pictures are missing, so they were left out.")
            case .unknownElements: ("1 element made by a newer version was left out.", "# elements made by a newer version were left out.")
            case .unknownStyles: ("1 kind of text style is unknown to this version and was left out.", "# text styles are unknown to this version and were left out.")
            case .controlCharacters: ("1 invisible control character was left out. Word files cannot hold it.", "# invisible control characters were left out. Word files cannot hold them.")
            case .trackedInsertions: ("1 tracked insertion was accepted.", "# tracked insertions were accepted.")
            case .trackedMoves: ("1 tracked move was accepted.", "# tracked moves were accepted.")
            case .trackedFormatting: ("1 tracked formatting change was accepted.", "# tracked formatting changes were accepted.")
            case .endnotes: ("1 endnote became a footnote.", "# endnotes became footnotes.")
            case .noteMarks: ("1 note had its own mark instead of a number. It is numbered now.", "# notes had their own marks instead of numbers. They are numbered now.")
            case .fields: ("1 automatic field became plain text.", "# automatic fields became plain text.")
            case .internalLinks: ("1 link to another place in the document became plain text.", "# links to other places in the document became plain text.")
            case .pictureLinks: ("1 picture was also a link. The link was left out.", "# pictures were also links. The links were left out.")
            case .croppedPictures: ("1 picture was cropped or turned in the document. The whole picture was brought in.", "# pictures were cropped or turned in the document. The whole pictures were brought in.")
            case .listNumbers: ("1 list item lost its bullet or number. Its text was kept.", "# list items lost their bullets or numbers. Their text was kept.")
            case .headingNumbers: ("1 heading had an automatic number, which was left out.", "# headings had automatic numbers, which were left out.")
            case .highlights: ("1 highlight was removed. Its text was kept.", "# highlights were removed. Their text was kept.")
            case .colours: ("1 passage in color became ordinary text.", "# passages in color became ordinary text.")
            case .capitals: ("1 passage shown in capitals is now as it was typed.", "# passages shown in capitals are now as they were typed.")
            case .alignment: ("1 centered or right-aligned paragraph became an ordinary one.", "# centered or right-aligned paragraphs became ordinary ones.")
            case .indentedQuotes: ("1 paragraph indented on both sides became a quote.", "# paragraphs indented on both sides became quotes.")
            case .dropCaps: ("1 drop cap was joined to its paragraph again.", "# drop caps were joined to their paragraphs again.")
            case .symbols: ("1 symbol from a special font became an ordinary character.", "# symbols from special fonts became ordinary characters.")
            case .titleFormatting: ("1 title lost its formatting. Its words were kept.", "# titles lost their formatting. Their words were kept.")
            case .titleElements: ("1 picture or note in a title moved to a paragraph below it.", "# pictures or notes in titles moved to paragraphs below them.")
            case .pageBreaks: ("1 page break was left out. Pages are laid out later.", "# page breaks were left out. Pages are laid out later.")
            case .blankLines: ("1 blank line used for spacing was left out.", "# blank lines used for spacing were left out.")
            case .brokenLines: ("1 line break became a new paragraph. In the document the two look the same.", "# line breaks became new paragraphs. In the document the two look the same.")
            case .appearance: ("1 paragraph had its own fonts, sizes or spacing. It follows the design of the book now.", "# paragraphs had their own fonts, sizes or spacing. They follow the design of the book now.")
            case .insertedFiles: ("1 file inside the document became part of its text.", "# files inside the document became part of its text.")
            case .dualDialogue: ("1 speech stood beside another. It follows it now.", "# speeches stood beside others. They follow them now.")
            case .lyrics: ("1 sung line became an ordinary one.", "# sung lines became ordinary ones.")
            case .guessedLetters: ("The file is an older kind that doesn’t say how its accents and quotation marks are written. Look through them once.", "# files are an older kind that doesn’t say how accents and quotation marks are written. Look through them once.")
            case .looksWithoutPlace: ("1 paragraph lost a look, a link or a language that Fountain files cannot name.", "# paragraphs lost looks, links or languages that Fountain files cannot name.")
            case .linesWithoutName: ("1 line had no name above it and became action.", "# lines had no name above them and became action.")
            case .notCompared: ("Pages didn’t say which words are in the document, so nothing could be compared. Look through the text once.", "# documents could not be compared with their Word copies. Look through the text once.")
            case .nestedNotes: ("1 footnote inside another was added to the end of the outer one.", "# footnotes inside others were added to the end of the outer ones.")
            case .convertedPictures: ("1 picture was converted to a type Word can show.", "# pictures were converted to a type Word can show.")
            case .pictureDetails: ("Hidden details, such as where it was taken, were removed from 1 picture.", "Hidden details, such as where they were taken, were removed from # pictures.")
            case .clashingStyles: ("1 passage was both raised and lowered. Word can show only one, so it is raised.", "# passages were both raised and lowered. Word can show only one, so they are raised.")
            case .textKinds: ("1 paragraph of a kind Word files cannot name became an ordinary one.", "# paragraphs of kinds Word files cannot name became ordinary ones.")
            case .headingLevels: ("1 heading was too deep for Word and moved up.", "# headings were too deep for Word and moved up.")
            case .sections: ("1 chapter or other section.", "# chapters and other sections.")
            case .sceneBreaks: ("1 scene break.", "# scene breaks.")
            case .paragraphs: ("1 paragraph.", "# paragraphs.")
            case .headings: ("1 heading.", "# headings.")
            case .emphasis: ("Bold or italic in 1 paragraph.", "Bold or italic in # paragraphs.")
            case .otherMarks: ("Underline, strikethrough, small capitals, raised or lowered text in 1 paragraph.", "Underline, strikethrough, small capitals, raised or lowered text in # paragraphs.")
            case .quotes: ("1 paragraph of quotation, letter or verse.", "# paragraphs of quotation, letter or verse.")
            case .lineBreaks: ("Line breaks in 1 paragraph.", "Line breaks in # paragraphs.")
            case .notes: ("1 footnote.", "# footnotes.")
            case .pictures: ("1 picture.", "# pictures.")
            case .captions: ("1 picture caption.", "# picture captions.")
            case .alternativeText: ("The description of 1 picture.", "The descriptions of # pictures.")
            case .links: ("1 link.", "# links.")
            case .languages: ("Another language marked in 1 paragraph.", "Other languages marked in # paragraphs.")
            case .rightToLeft: ("1 right-to-left paragraph.", "# right-to-left paragraphs.")
            }
        }
    }
}
