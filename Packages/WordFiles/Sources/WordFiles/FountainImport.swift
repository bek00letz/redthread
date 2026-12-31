import Foundation
import NaturalLanguage
import ProjectModel

extension WordManuscript {
    /// A Fountain file, read into the same manuscript as a Word file. From here on everything is the same: what was found is
    /// shown first, and what can't be taken is in the report with its words.
    public static func readFountain(from file: URL) throws -> WordManuscript {
        guard let facts = try? file.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey]) else { throw WordFileError.unreadable }
        if facts.isDirectory == true || (facts.fileSize ?? 0) > FountainReader.mostBytes { throw WordFileError.notFountain }
        guard let data = try? Data(contentsOf: file) else { throw WordFileError.unreadable }
        return try readFountain(data)
    }

    public static func readFountain(_ data: Data) throws -> WordManuscript {
        guard data.count <= FountainReader.mostBytes, let text = FountainReader.text(data) else { throw WordFileError.notFountain }
        if Fountain.isBlank(text) { throw WordFileError.empty }
        var reader = FountainReader()
        reader.read(text)
        return WordManuscript(
            drafts: reader.drafts, title: reader.title, author: reader.author, language: FountainReader.language(of: reader.drafts),
            form: .screenplay, report: reader.report, structure: reader.structure()
        )
    }
}

private struct FountainReader {
    /// A long screenplay has 200,000 letters.
    static let mostBytes = 32 << 20

    private(set) var drafts: [DraftParagraph] = []
    private(set) var report = WordReport()
    private(set) var title: String?, author: String?

    private var acts: Set<Int> = [], headings: Set<Int> = []
    /// Where the script begins, behind the title page.
    private var body = 0
    private var startsPage = false

    // MARK: The file

    static func text(_ data: Data) -> String? {
        var text: String?
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            text = String(data: data, encoding: .utf16)
        } else {
            // Plain text holds no zero.
            if data.contains(0) { return nil }
            // Files from before everybody wrote UTF-8.
            text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252)
        }
        guard var scalars = text?.unicodeScalars else { return nil }
        if scalars.first == "\u{FEFF}" { scalars.removeFirst() }
        return String(scalars)
    }

    /// Fountain doesn't say. A guess that isn't sure counts as English, like everywhere else.
    static func language(of drafts: [DraftParagraph]) -> LanguageTag {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String(drafts.lazy.filter { [.action, .dialogue].contains($0.block.kind) }.map(\.block.plain).joined(separator: "\n").prefix(20_000)))
        guard let best = recognizer.languageHypotheses(withMaximum: 1).first, best.value > 0.8 else { return "en" }
        return LanguageName.inProject(best.key.rawValue) ?? "en"
    }

    func structure() -> WordStructure {
        func place(_ index: Int, _ reasons: [WordStructure.Reason], _ kind: WordStructure.Kind, title: Bool) -> WordStructure.Place {
            .init(paragraph: index, reasons: reasons, suggestion: kind, choice: kind, usesParagraphAsTitle: title)
        }
        let places = drafts.indices.compactMap { index -> WordStructure.Place? in
            if index == 0, body > 0 { return place(0, [], .section(role: .titlePage, zone: .front, depth: 0), title: drafts[0].role == .title) }
            if acts.contains(index) { return place(index, [.wording], .section(role: .act, zone: .body, depth: 0), title: true) }
            if index == body { return place(index, [], .section(role: .script, zone: .body, depth: 0), title: false) }
            return headings.contains(index) ? place(index, [.sceneHeading], .scene, title: false) : nil
        }
        return WordStructure(places: places, blankLines: .keep, asksAboutBlankLines: false, usualGap: 0, gaps: [:])
    }

    // MARK: Lines

    /// A line without the notes and the passages set aside in it.
    private struct Line {
        var text = ""
        /// Those, with their words. They are named where the line was.
        var taken: [(WordReport.Subject, String)] = []
        /// Nothing else stood in it, so it isn't an empty line either.
        var isGone: Bool { !taken.isEmpty && Fountain.isBlank(text) }
    }

    /// Finds `[[notes]]` and `/* passages set aside */`, which may go over several lines. What isn't closed is only text.
    private static func lines(_ text: String) -> [Line] {
        var raw: [Unicode.Scalar] = []
        for scalar in text.unicodeScalars {
            if scalar == "\n", raw.last == "\r" { raw[raw.count - 1] = "\n" } else { raw.append(scalar) }
        }
        for index in raw.indices where raw[index] == "\r" { raw[index] = "\n" }
        func string(_ range: Range<Int>) -> String {
            var result = String.UnicodeScalarView()
            result.append(contentsOf: raw[range])
            return String(result)
        }
        func isPair(_ first: Unicode.Scalar, _ second: Unicode.Scalar, at index: Int) -> Bool {
            index + 1 < raw.count && raw[index] == first && raw[index + 1] == second
        }
        // The last end there is, so that a sign nobody closes doesn't send every other one through the whole file.
        let lastAside = raw.indices.last { isPair("*", "/", at: $0) } ?? -1, lastNote = raw.indices.last { isPair("]", "]", at: $0) } ?? -1
        // Up to here no note is closed.
        var noNote = 0
        /// The end of what begins here. A note ends at an empty line, unless that has two spaces.
        func end(from start: Int) -> Int? {
            let isNote = raw[start] == "["
            if isNote, start < noNote { return nil }
            var index = start + 2
            while index <= (isNote ? lastNote : lastAside) {
                if isNote ? isPair("]", "]", at: index) : isPair("*", "/", at: index) {
                    // "[[which [door]]]" ends with the last of them.
                    return isNote && index + 2 < raw.count && raw[index + 2] == "]" ? index + 3 : index + 2
                }
                if isNote, isPair("\n", "\n", at: index) {
                    noNote = index
                    return nil
                }
                index += 1
            }
            return nil
        }
        var result: [Line] = [], line = Line(), kept = String.UnicodeScalarView(), index = 0
        while index < raw.count {
            if raw[index] == "\\", index + 1 < raw.count, raw[index + 1] != "\n" {
                kept.append(contentsOf: raw[index...(index + 1)])
                index += 2
            } else if isPair("[", "[", at: index) || isPair("/", "*", at: index), let end = end(from: index) {
                line.taken.append((raw[index] == "[" ? .scriptNotes : .setAside, Fountain.trimmed(string((index + 2)..<(end - 2)))))
                index = end
            } else if raw[index] == "\n" {
                line.text = String(kept)
                result.append(line)
                (line, kept) = (Line(), .init())
                index += 1
            } else {
                kept.append(raw[index])
                index += 1
            }
        }
        line.text = String(kept)
        return result + [line]
    }

    mutating func read(_ text: String) {
        var lines = Self.lines(text)[...]
        readTitlePage(&lines)
        body = drafts.count
        readScript(Array(lines))
    }

    // MARK: The title page

    private mutating func readTitlePage(_ lines: inout ArraySlice<Line>) {
        let page = lines.prefix { $0.isGone || !Fountain.isBlank($0.text) }
        let written = page.filter { !$0.isGone }
        guard let first = written.first, Fountain.titleEntry(first.text) != nil,
              written.contains(where: { line in Fountain.titleEntry(line.text).map { Fountain.isTitleKey($0.key) } ?? false }),
              // Every other line belongs to the one above, and is indented to say so.
              written.allSatisfy({ Fountain.titleEntry($0.text) != nil || $0.text.unicodeScalars.first?.properties.isWhitespace == true }) else { return }
        lines = lines.dropFirst(page.count)
        var entries: [(key: String, lines: [String])] = []
        for line in page {
            for (subject, words) in line.taken { report.add(subject, text: words) }
            if line.isGone { continue }
            if let entry = Fountain.titleEntry(line.text) {
                entries.append((entry.key, entry.value.isEmpty ? [] : [entry.value]))
            } else {
                entries[entries.count - 1].lines.append(Fountain.trimmed(line.text))
            }
        }
        var hasMore = false, shown: [DraftParagraph] = []
        for (key, lines) in entries where !lines.isEmpty {
            let words = lines.map(Fountain.plain)
            switch key.lowercased() {
            case "title" where title == nil: title = words.joined(separator: " ")
            case let key where Fountain.isTitleKey(key):
                let isAuthor = key.hasPrefix("author")
                if isAuthor, author == nil { author = words.joined(separator: ", ") }
                hasMore = hasMore || !isAuthor
                shown += lines.map { paragraph(.paragraph, $0) }
            // Something another app keeps there. Nobody would print it.
            default: report.add(.documentDetails, text: "\(key): \(words.joined(separator: "\n"))")
            }
        }
        // A title and a name are on the title page anyway. With more on it, it is a page of its own, in its own words.
        guard hasMore else { return }
        if let title { drafts.append(DraftParagraph(block: DraftBlock(inlines: [.text(DraftText(text: title))]), role: .title)) }
        drafts += shown
    }

    // MARK: The script

    private enum Place { case free, action, speech }

    private mutating func readScript(_ lines: [Line]) {
        var place = Place.free, blanks = 0, spaces = 0, isAbsorbing = false
        for (index, line) in lines.enumerated() {
            // Known once the line itself is a paragraph.
            defer { for (subject, words) in line.taken { report.add(subject, at: here, text: words) } }
            if line.isGone {
                // The empty line below it goes with it.
                isAbsorbing = blanks > 0
                continue
            }
            if Fountain.isBlank(line.text) {
                if place == .speech, line.text.unicodeScalars.count >= 2 {
                    spaces += 1
                    continue
                }
                if isAbsorbing, spaces == 0 { isAbsorbing = false } else { blanks += 1 }
                blanks += spaces
                (place, spaces) = (.free, 0)
                continue
            }
            if place == .speech {
                for _ in 0..<spaces { add(.dialogue, "") }
                spaces = 0
                readSpeech(line.text)
                continue
            }
            let next = lines[(index + 1)...].first { !$0.isGone }
            let kind = Fountain.kind(of: line.text, isAfterBlank: place == .free, isBeforeBlank: next.map { Fountain.isBlank($0.text) } ?? true)
            if [.section, .synopsis, .pageBreak].contains(kind) {
                let isAct = kind == .section && Fountain.isAct(Self.words(of: line.text, without: "#"))
                if isAct { keepSpace(blanks) }
                isAbsorbing = !isAct && blanks > 0
                if isAct { blanks = 0 }
                readMark(line.text, kind)
                place = .free
                continue
            }
            if kind == .action, place == .action {
                continueAction(line.text)
                continue
            }
            keepSpace(blanks)
            (blanks, isAbsorbing) = (0, false)
            place = readElement(line.text, kind)
        }
        if startsPage { report.add(.pageBreaks, at: here) }
    }

    /// One empty line only separates. Each one more was put there.
    private mutating func keepSpace(_ blanks: Int) { for _ in 0..<max(0, blanks - 1) { add(.action, "") } }

    private mutating func readSpeech(_ line: String) {
        let line = Fountain.trimmed(line)
        if line.firstSign == "~" {
            report.add(.lyrics, at: .init(paragraph: drafts.count))
            add(.dialogue, Fountain.trimmed(line.withoutFirstSign))
        } else if Fountain.isAside(line) {
            add(.parenthetical, Fountain.trimmed(line.withoutFirstSign.withoutLastSign))
        } else {
            add(.dialogue, line)
        }
    }

    /// Lines that are only for whoever writes.
    private mutating func readMark(_ line: String, _ kind: Fountain.Kind) {
        switch kind {
        case .pageBreak: startsPage = true
        case .synopsis: report.add(.synopses, at: here, text: Self.words(of: line, without: "="))
        default:
            let words = Self.words(of: line, without: "#")
            guard Fountain.isAct(words) else { return report.add(.scriptSections, at: here, text: words) }
            acts.insert(drafts.count)
            // The page counts the acts itself, so "Act 2" in second place says nothing new.
            let count = "Act \(acts.count)", isCounted = words == count || words.unicodeScalars.starts(with: (count + ": ").unicodeScalars)
            var draft = paragraph(.paragraph, "")
            draft.role = .heading(1)
            draft.block.append(DraftText(text: isCounted ? String(words.unicodeScalars.dropFirst(count.count + 2)) : words))
            append(draft)
        }
    }

    private mutating func readElement(_ line: String, _ kind: Fountain.Kind) -> Place {
        let line = kind == .action ? line : Fountain.trimmed(line), rest = Fountain.trimmed(line.withoutFirstSign)
        switch kind {
        case .heading:
            var words = line.firstSign == "." ? rest : line
            if let number = Fountain.sceneNumber(in: words) {
                report.add(.sceneNumbers, at: .init(paragraph: drafts.count), text: number.number)
                words = String(words[..<number.range.lowerBound])
            }
            headings.insert(drafts.count)
            add(.sceneHeading, words)
        case .cue:
            var words = line.firstSign == "@" ? rest : line
            if words.unicodeScalars.count > 1, words.lastSign == "^", !Fountain.isEscaped(words.unicodeScalars.index(before: words.endIndex), in: words) {
                report.add(.dualDialogue, at: .init(paragraph: drafts.count))
                words = Fountain.trimmed(words.withoutLastSign)
            }
            add(.cue, words)
            return .speech
        case .transition: add(.transition, line.firstSign == ">" ? rest : line)
        case .centred:
            report.add(.alignment, at: .init(paragraph: drafts.count))
            add(.action, Fountain.trimmed(rest.withoutLastSign))
        case .lyric:
            report.add(.lyrics, at: .init(paragraph: drafts.count))
            add(.action, rest)
        default:
            add(.action, Self.withoutSign(line))
            return .action
        }
        return .free
    }

    /// The lines of an action stay one paragraph, broken where they are broken in the file.
    private mutating func continueAction(_ line: String) {
        drafts[drafts.count - 1].block.append(DraftText(text: "\u{2028}"))
        for run in Self.runs(Self.withoutSign(line)) { drafts[drafts.count - 1].block.append(run) }
    }

    private static func withoutSign(_ line: String) -> String {
        Fountain.trimmed(line).firstSign == "!" ? String(line.unicodeScalars.drop { $0 != "!" }.dropFirst()) : line
    }

    private static func words(of line: String, without sign: Unicode.Scalar) -> String {
        Fountain.plain(Fountain.trimmed(String(Fountain.trimmed(line).unicodeScalars.drop { $0 == sign })))
    }

    // MARK: Paragraphs

    /// Where something is that has no paragraph of its own: in the last one, or behind it.
    private var here: WordReport.Place { .init(paragraph: max(0, drafts.count - 1)) }

    private mutating func add(_ kind: BlockKind, _ line: String) { append(paragraph(kind, line)) }

    private mutating func append(_ paragraph: DraftParagraph) {
        var paragraph = paragraph
        if startsPage, !paragraph.isBlank || acts.contains(drafts.count) { (paragraph.startsPage, startsPage) = (true, false) }
        drafts.append(paragraph)
    }

    private func paragraph(_ kind: BlockKind, _ line: String) -> DraftParagraph {
        var block = DraftBlock(kind: kind)
        for run in Self.runs(line) { block.append(run) }
        return DraftParagraph(block: block)
    }

    private static func runs(_ line: String) -> [DraftText] {
        Fountain.read(line).split { $0.look }.map { DraftText(text: $0.words, styles: $0[0].look.inProject) }
    }
}

extension [Fountain.Letter] {
    /// Neighbours that look the same.
    fileprivate func split(_ look: (Fountain.Letter) -> Fountain.Look) -> [[Fountain.Letter]] {
        var result: [[Fountain.Letter]] = []
        for letter in self {
            if let last = result.last?.last, look(last) == look(letter) { result[result.count - 1].append(letter) } else { result.append([letter]) }
        }
        return result
    }
}
