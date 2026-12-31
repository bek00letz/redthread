import Foundation
import ProjectModel

/// A script as a Fountain file, and what that doesn't hold. The words are those of the project, so a name stands there
/// as it was typed and comes back as it was.
public struct FountainExport: Sendable {
    public let text: String
    public let report: WordReport
    public var data: Data { Data(text.utf8) }

    public static func make(from project: Project) -> FountainExport {
        var writer = FountainWriter(project)
        writer.write()
        return FountainExport(text: writer.text, report: writer.report)
    }
}

private struct FountainWriter {
    typealias Letter = Fountain.Letter

    let project: Project
    let form: ProjectForm
    private(set) var text = ""
    private(set) var report = WordReport()
    private let numbers: [SectionID: Int]
    private var titlePage: SectionID?
    private var hasSection = false

    init(_ project: Project) {
        self.project = project
        form = .named(project.form)
        numbers = project.sectionNumbers
    }

    mutating func write() {
        writeTitlePage()
        for zone in [OutlineZone.front, .body, .back] {
            for node in project.outline[zone] { write(node, depth: 1) }
        }
        report.add(.unplacedSections, count: project.outline[.unplaced].reduce(0) { $0 + $1.count })
        report.add(.storyRecord, count: project.items.count)
        report.add(.privateDecisions, count: project.decisions.count)
    }

    // MARK: The title page

    /// The author's own has their words between the title and the name, or all of them if the name is among them.
    private mutating func writeTitlePage() {
        let own = project.outline[.front].compactMap { project.sections[$0.section] }.first { section in
            section.header.role == .titlePage && (!section.title.isEmpty || section.blocks.contains { $0.length > 0 })
        }
        titlePage = own?.id
        let title = own.flatMap { $0.title.isEmpty ? nil : $0.title } ?? project.title
        let lines = own.map { section in section.blocks.flatMap { lines(of: $0, nil) }.map(\.trimmed).filter { !$0.isEmpty } } ?? []
        var entries: [(key: String, lines: [String])] = []
        if !oneLine(title.string).isEmpty { entries.append(("Title", [Fountain.written(oneLine(title.string))])) }
        let author = oneLine(project.author.string)
        // What stands behind the name has a place of its own, so the order stays.
        let place = author.isEmpty ? nil : lines.firstIndex { $0.words == author.words }
        let before = lines[..<(place ?? lines.count)], after = lines[(place.map { $0 + 1 } ?? lines.count)...]
        if !before.isEmpty { entries.append(("Credit", before.map(Fountain.written))) }
        if !author.isEmpty, place != nil || !lines.contains(where: { $0.words.contains(author.words) }) {
            entries.append(("Author", [Fountain.written(author)]))
        }
        if !after.isEmpty { entries.append(("Notes", after.map(Fountain.written))) }
        for (key, lines) in entries {
            text += lines.count == 1 ? "\(key): \(lines[0])\n" : "\(key):\n" + lines.map { "    \($0)\n" }.joined()
        }
    }

    // MARK: Acts and scenes

    private mutating func write(_ node: OutlineNode, depth: Int) {
        let isThere = project.sections[node.section].map { write($0, depth: depth) } ?? false
        for child in node.children { write(child, depth: isThere ? depth + 1 : depth) }
    }

    /// False if there was nothing in it to write.
    private mutating func write(_ section: ProjectSection, depth: Int) -> Bool {
        report.add(.privateNotes, count: (section.headNote.isEmpty ? 0 : 1) + section.scenes.count { !$0.headNote.isEmpty })
        if section.id == titlePage { return true }
        let written = section.scenes.filter { !$0.isUnwritten }
        report.add(.unwrittenScenes, count: section.scenes.count - written.count)
        report.add(.sceneTitles, count: written.count { !$0.title.isEmpty })
        let opening = section.opening.count == 1 && section.opening[0].length == 0 ? [] : section.opening
        let title = oneLine(section.title.string)
        guard !title.isEmpty || !opening.isEmpty || !written.isEmpty else {
            report.add(.emptySections)
            return false
        }
        if hasSection { add("===") }
        hasSection = true
        if let name = name(of: section, title) { add(String(repeating: "#", count: depth) + " " + Fountain.written(name)) }
        let language = section.header.language ?? project.language
        for blocks in [opening] + written.map(\.blocks) { write(blocks, language) }
        return true
    }

    /// "Act 2: The tide". The words are Fountain's and are never printed, so they are English everywhere.
    private func name(of section: ProjectSection, _ title: [Letter]) -> [Letter]? {
        guard section.header.role == .act, let number = numbers[section.id], !Fountain.isAct(title.words) else { return title.isEmpty ? nil : title }
        return letters("Act \(number)" + (title.isEmpty ? "" : ": ")) + title
    }

    // MARK: Lines

    /// Every element has a blank line above it. The lines of a speech have none between them.
    private mutating func add(_ line: String) { text += (text.isEmpty ? "" : "\n") + line + "\n" }

    private mutating func write(_ blocks: [TextBlock], _ language: LanguageTag) {
        let marks = form.marks(around: blocks, in: language)
        let all = zip(blocks, marks).compactMap { block, marks -> (block: TextBlock, lines: [[Letter]])? in
            let lines = lines(of: block, block.kind == .parenthetical ? nil : marks)
            // A picture alone leaves nothing behind, not even an empty line.
            return lines.allSatisfy(\.isBlank) && block.inlines.contains(where: \.isElement) ? nil : (block, lines)
        }
        func isEmpty(_ index: Int) -> Bool { all[index].lines.allSatisfy(\.isBlank) }
        /// Whether the speech goes on behind this line, maybe after empty ones.
        func goesOn(after index: Int) -> Bool {
            for next in (index + 1)..<max(index + 1, all.count) {
                guard [.dialogue, .parenthetical].contains(all[next].block.kind) else { return false }
                if !isEmpty(next) { return true }
            }
            return false
        }
        var isSpeaking = false
        for (index, (block, lines)) in all.enumerated() {
            if isEmpty(index) {
                isSpeaking = isSpeaking && goesOn(after: index)
                // Two spaces are an empty line of a speech, which would be over at a line without them.
                text += isSpeaking ? "  \n" : "\n"
                continue
            }
            let line = Fountain.written(together(lines))
            switch block.kind {
            case .sceneHeading:
                isSpeaking = false
                add(heading(line))
            case .transition:
                isSpeaking = false
                let isKnown = Fountain.kind(of: line, isAfterBlank: true, isBeforeBlank: true) == .transition && line.firstSign != ">"
                add(isKnown ? line : "> " + (line.lastSign == "<" ? line.withoutLastSign + "\\<" : line))
            case .cue:
                isSpeaking = goesOn(after: index)
                let line = line.lastSign == "^" ? line.withoutLastSign + "\\^" : line
                let isKnown = isSpeaking && !isEmpty(index + 1) && line.firstSign != "@"
                    && Fountain.kind(of: line, isAfterBlank: true, isBeforeBlank: false) == .cue
                add(isKnown ? line : "@" + line)
            case .parenthetical where isSpeaking:
                text += "(" + Fountain.written(withoutBrackets(together(lines))) + ")\n"
            case .dialogue where isSpeaking:
                for line in lines.map(\.trimmed) where !line.isEmpty {
                    let line = Fountain.written(line)
                    text += (line.firstSign == "~" ? "\\" : "") + line + "\n"
                }
            default:
                isSpeaking = false
                if [.dialogue, .parenthetical].contains(block.kind) { report.add(.linesWithoutName, text: block.plainText) }
                let shown = block.kind == .parenthetical ? [letters("(") + withoutBrackets(together(lines)) + letters(")")] : lines
                for paragraph in shown.split(whereSeparator: \.isBlank) { writeAction(paragraph.map { Fountain.written($0) }) }
            }
        }
    }

    /// A `!` stands in front of whatever would be taken for something else.
    private mutating func writeAction(_ lines: [String]) {
        for (index, line) in lines.enumerated() {
            var needsSign = Fountain.kind(of: line, isAfterBlank: index == 0, isBeforeBlank: index == lines.count - 1) != .action
                || Fountain.trimmed(line).firstSign == "!"
            if text.isEmpty, let entry = Fountain.titleEntry(line), Fountain.isTitleKey(entry.key) { needsSign = true }
            let line = (needsSign ? "!" : "") + line
            if index == 0 { add(line) } else { text += line + "\n" }
        }
    }

    private func heading(_ line: String) -> String {
        var line = line
        if let number = Fountain.sceneNumber(in: line), let sign = line[number.range].firstIndex(of: "#") { line.insert("\\", at: sign) }
        if line.firstSign == "." { return ".\\" + line }
        return Fountain.kind(of: line, isAfterBlank: true, isBeforeBlank: true) == .heading ? line : "." + line
    }

    /// The page shows one pair, also where the author typed them.
    private func withoutBrackets(_ line: [Letter]) -> [Letter] {
        ProjectForm.isInBrackets(line.words) ? Array(line.dropFirst().dropLast()).trimmed : line
    }

    // MARK: Words

    private func letters(_ words: String, _ look: Fountain.Look = []) -> [Letter] { words.unicodeScalars.map { Letter(scalar: $0, look: look) } }

    /// A name or a heading is one line, also where a line was broken in it.
    private func together(_ lines: [[Letter]]) -> [Letter] {
        Array(lines.map(\.trimmed).filter { !$0.isEmpty }.joined(separator: letters(" ")))
    }

    private func oneLine(_ words: String) -> [Letter] { together(split(letters(words))) }

    private func split(_ letters: [Letter]) -> [[Letter]] {
        letters.split(omittingEmptySubsequences: false) { ["\n", "\r", "\u{2028}", "\u{2029}"].contains($0.scalar) }.map(Array.init)
    }

    /// The lines of a paragraph, with the marks the page puts around it.
    private mutating func lines(of block: TextBlock, _ marks: QuotationMarks?) -> [[Letter]] {
        var all: [Letter] = marks?.before.map { letters($0) } ?? [], place = 0
        var closing = marks?.after
        func isPlain(_ marks: Marks) -> Bool {
            marks.styles.allSatisfy { style in !style.isLook || Fountain.Look.styles.contains { $0.0 == style } } && marks.link == nil && marks.language == nil
        }
        var losesLooks = false
        for inline in block.inlines {
            switch inline {
            case .text(let words, let style):
                losesLooks = losesLooks || !isPlain(style)
                for scalar in words.string.unicodeScalars {
                    if let after = closing, let end = marks?.end, place >= end { all += letters(after); closing = nil }
                    all.append(Letter(scalar: scalar, look: Fountain.Look(style.styles)))
                    place += scalar.utf16.count
                }
            case .footnote:
                place += 1
                report.add(.footnotesWithoutPlace)
            case .picture:
                place += 1
                report.add(.picturesWithoutPlace)
            case .unknown:
                place += 1
                report.add(.unknownElements)
            }
        }
        if let closing { all += letters(closing) }
        if losesLooks { report.add(.looksWithoutPlace) }
        return split(all)
    }
}
