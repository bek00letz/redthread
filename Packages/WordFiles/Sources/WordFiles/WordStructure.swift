import Foundation
import ProjectModel

/// How a manuscript could be divided into chapters and scenes. A proposal: every place has its reasons, and the
/// author can change any of them before a project is made.
public struct WordStructure: Hashable, Sendable {
    public enum Reason: Hashable, Sendable, Codable {
        /// The paragraph has a heading style. The name is the one the author sees in Word.
        case heading(style: String, level: Int)
        /// The words themselves say so, such as "Chapter 4" or "Prologue".
        case wording
        case newPage
        /// A line with only a sign such as `***`.
        case ornament(String)
        case rule
        case blankLine
        /// The file names this place itself, because it was made by an export.
        case marked

        /// Can be shown as it is.
        public var sentence: String {
            switch self {
            case .heading(let style, _): "Styled as “\(style)”"
            case .wording: "Reads like a title"
            case .newPage: "Starts on a new page"
            case .ornament(let sign): "A line with only “\(sign)”"
            case .rule: "A line across the page"
            case .blankLine: "A blank line"
            case .marked: "Marked in the file"
            }
        }
    }

    /// What begins at a place.
    public enum Kind: Hashable, Sendable {
        /// Depth 0 is the top. A chapter inside a part has depth 1.
        case section(role: SectionRole, zone: OutlineZone, depth: Int)
        case scene
        /// Nothing. The text simply goes on.
        case text

        public var isSection: Bool { if case .section = self { true } else { false } }
    }

    public struct Place: Hashable, Sendable, Identifiable {
        /// The paragraph it begins at. For an ornament or a blank line, that line.
        public let paragraph: Int
        public let reasons: [Reason]
        /// What this place would be if it counts. Kept when the author turns it off, so it can be turned on again.
        public let suggestion: Kind
        /// What it will be. Change it freely.
        public var choice: Kind
        /// Whether the words of this paragraph become the title instead of staying in the text.
        public var usesParagraphAsTitle: Bool

        public var id: Int { paragraph }

        public init(paragraph: Int, reasons: [Reason], suggestion: Kind, choice: Kind, usesParagraphAsTitle: Bool) {
            self.paragraph = paragraph
            self.reasons = reasons
            self.suggestion = suggestion
            self.choice = choice
            self.usesParagraphAsTitle = usesParagraphAsTitle
        }
    }

    /// What blank lines mean in this manuscript.
    public enum BlankLines: Hashable, Sendable, CaseIterable {
        case sceneBreaks
        /// Only space between paragraphs. They are left out, and larger gaps still separate scenes.
        case spacing
        /// They stay in the text as empty paragraphs.
        case keep
    }

    /// In reading order, one for each paragraph at most.
    public private(set) var places: [Place]
    public private(set) var blankLines: BlankLines
    /// Worth asking "Do blank lines separate scenes?", because the file does not make it certain.
    public let asksAboutBlankLines: Bool
    /// How many blank lines count as space, where they do.
    private let usualGap: Int
    private let gaps: [Int: Int]

    init(places: [Place], blankLines: BlankLines, asksAboutBlankLines: Bool, usualGap: Int, gaps: [Int: Int]) {
        self.places = places
        self.blankLines = blankLines
        self.asksAboutBlankLines = asksAboutBlankLines
        self.usualGap = usualGap
        self.gaps = gaps
        treatBlankLines(as: blankLines)
    }

    /// The answer to the question about blank lines, for all of them at once.
    public mutating func treatBlankLines(as answer: BlankLines) {
        blankLines = answer
        for index in places.indices where places[index].reasons == [.blankLine] {
            let isLarge = gaps[places[index].paragraph, default: 1] > usualGap
            places[index].choice = answer == .sceneBreaks || (answer == .spacing && isLarge) ? .scene : .text
        }
    }

    /// Changes what begins at a paragraph, also where nothing was suggested.
    public mutating func set(_ kind: Kind, at paragraph: Int, usesParagraphAsTitle: Bool? = nil) {
        if let index = places.firstIndex(where: { $0.paragraph == paragraph }) {
            places[index].choice = kind
            if let usesParagraphAsTitle { places[index].usesParagraphAsTitle = usesParagraphAsTitle }
            return
        }
        let place = Place(
            paragraph: paragraph, reasons: [], suggestion: kind, choice: kind,
            usesParagraphAsTitle: usesParagraphAsTitle ?? false
        )
        places.insert(place, at: places.firstIndex { $0.paragraph > paragraph } ?? places.count)
    }

    public var sectionCount: Int { places.count { $0.choice.isSection } }
    /// Breaks between scenes. A chapter with one of them has two scenes.
    public var sceneBreakCount: Int { places.count { $0.choice == .scene } }
}

extension WordStructure {
    /// What a line would begin if it is a title by its words alone, such as "Chapter 4" or "Prologue".
    public static func role(ofLine line: String) -> SectionRole? { Wording.role(of: line) }

    /// A line that only separates scenes, such as `***`. It has no words to keep.
    public static func isSign(_ line: String) -> Bool { Ornament.isOne(line.trimmingCharacters(in: .whitespaces)) }
}

// MARK: - Finding it

extension WordManuscript {
    /// Suggests chapters and scenes from headings, page breaks, blank lines and ornaments.
    public func structure() -> WordStructure {
        var finder = StructureFinder(drafts: drafts, isOurs: isOurs, namesSceneBreaks: namesSceneBreaks)
        return finder.find()
    }
}

private struct StructureFinder {
    typealias Kind = WordStructure.Kind
    typealias Reason = WordStructure.Reason

    let drafts: [DraftParagraph]
    let isOurs: Bool
    let namesSceneBreaks: Bool
    var places: [WordStructure.Place] = []

    init(drafts: [DraftParagraph], isOurs: Bool, namesSceneBreaks: Bool) {
        self.drafts = drafts
        self.isOurs = isOurs
        self.namesSceneBreaks = namesSceneBreaks
    }

    mutating func find() -> WordStructure {
        if isOurs { return findMarked() }
        let headings = findHeadings()
        let firstSection = headings.keys.min()
        let usesPages = headings.isEmpty && pagesLookLikeChapters
        let ornaments = drafts.indices.filter { sceneSign($0) != nil }

        // What blank lines mean depends on how many there are.
        var gaps: [Int: Int] = [:]
        var words = 0
        var index = 0
        while index < drafts.count {
            guard drafts[index].isBlank else {
                words += 1
                index += 1
                continue
            }
            let start = index
            while index < drafts.count, drafts[index].isBlank { index += 1 }
            let isInside = start > 0 && index < drafts.count
                && !isEdge(start - 1, headings) && !isEdge(index, headings) && !drafts[start..<min(index + 1, drafts.count)].contains(where: \.startsPage)
            if isInside { gaps[start] = index - start }
        }
        let isSpacing = gaps.count >= 3 && gaps.count * 4 >= words
        let usual = isSpacing ? mostCommon(gaps.values) : 0
        let blankLines: WordStructure.BlankLines =
            if isSpacing { .spacing } else if gaps.isEmpty || !ornaments.isEmpty { .keep } else { .sceneBreaks }

        for index in drafts.indices {
            let draft = drafts[index]
            var reasons: [Reason] = []
            if case .heading(let level) = draft.role, !draft.isBlank || draft.hasAutomaticNumber {
                reasons.append(.heading(style: draft.styleName, level: level))
            }
            let wording = Wording.role(of: draft.block.plain)
            if wording != nil, !draft.isBlank { reasons.append(.wording) }
            if draft.startsPage, index > 0 { reasons.append(.newPage) }

            if let heading = headings[index] {
                add(index, reasons, heading.kind, isOn: heading.isOn, title: !draft.isBlank)
            } else if draft.startsPage, index > 0, let next = drafts[index...].firstIndex(where: { !$0.isBlank }),
                      headings[next] == nil, index == next || !drafts[(index + 1)...next].contains(where: \.startsPage) {
                let isFront = firstSection.map { index < $0 } ?? false
                let kind: Kind = isFront
                    ? .section(role: frontRole(at: next), zone: .front, depth: 0)
                    : .section(role: .chapter, zone: .body, depth: 0)
                add(index, reasons, kind, isOn: usesPages || isFront, title: false)
            } else if let sign = sceneSign(index) {
                add(index, [sign], .scene, isOn: !isAtEdge(index, headings), title: false)
            } else if case .sceneTitle = draft.role {
                add(index, [.heading(style: draft.styleName, level: 3)], .scene, isOn: true, title: true)
            } else if gaps[index] != nil {
                add(index, [.blankLine], .scene, isOn: false, title: false)
            }
        }
        nameTheBeginning(firstSection)
        return WordStructure(
            places: places, blankLines: blankLines, asksAboutBlankLines: !gaps.isEmpty && ornaments.isEmpty,
            usualGap: usual, gaps: gaps
        )
    }

    private mutating func add(_ index: Int, _ reasons: [Reason], _ kind: Kind, isOn: Bool, title: Bool) {
        places.append(WordStructure.Place(
            paragraph: index, reasons: reasons, suggestion: kind, choice: isOn ? kind : .text, usesParagraphAsTitle: title
        ))
    }

    private func mostCommon(_ values: some Sequence<Int>) -> Int {
        var counts: [Int: Int] = [:]
        for value in values { counts[value, default: 0] += 1 }
        return counts.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key ?? 0
    }

    /// Next to these, a blank line is only air.
    private func isEdge(_ index: Int, _ headings: [Int: (kind: Kind, isOn: Bool)]) -> Bool {
        headings[index] != nil || sceneSign(index) != nil || [.title, .subtitle].contains(drafts[index].role)
    }

    /// An ornament right under a title or at the very end divides nothing.
    private func isAtEdge(_ index: Int, _ headings: [Int: (kind: Kind, isOn: Bool)]) -> Bool {
        guard let before = drafts[..<index].lastIndex(where: { !$0.isBlank }),
              drafts[(index + 1)...].contains(where: { !$0.isBlank }) else { return true }
        return headings[before]?.isOn == true
    }

    private func sceneSign(_ index: Int) -> Reason? {
        let draft = drafts[index]
        let text = draft.block.plain.trimmingCharacters(in: .whitespaces)
        if draft.role == .sceneBreak { return .ornament(text) }
        if namesSceneBreaks { return nil }
        if draft.isRule { return .rule }
        guard draft.block.inlines.allSatisfy(\.isText), Ornament.isOne(text) else { return nil }
        return .ornament(text)
    }

    // MARK: Headings

    private func findHeadings() -> [Int: (kind: Kind, isOn: Bool)] {
        var levels: [(index: Int, level: Int)] = []
        for (index, draft) in drafts.enumerated() {
            if case .heading(let level) = draft.role, !draft.isBlank || draft.hasAutomaticNumber { levels.append((index, level)) }
        }
        let isStyled = !levels.isEmpty
        if !isStyled {
            for (index, draft) in drafts.enumerated() where draft.role == .plain && !draft.isBlank {
                if let role = Wording.role(of: draft.block.plain) { levels.append((index, role == .part ? 1 : 2)) }
            }
            if levels.allSatisfy({ $0.level == 2 }) { levels = levels.map { ($0.index, 1) } }
            if levels.isEmpty { levels = countedLines().map { ($0, 1) } }
        }
        let known = Set(levels.map(\.level)).sorted()
        guard let top = known.first else { return [:] }
        var chapterLevel = top
        var bookTitle: Int?
        if known.count > 1 {
            let next = known[1]
            let tops = levels.filter { $0.level == top }.count, nexts = levels.filter { $0.level == next }.count
            let isAlone = tops == 1 && levels.first?.level == top && nexts > 1
            let isNamedPart = levels.contains { $0.level == top && Wording.role(of: drafts[$0.index].block.plain) == .part }
            if isAlone, !isNamedPart, drafts.firstIndex(where: { !$0.isBlank }) == levels[0].index {
                // One large heading at the very start, above all others, is the name of the book.
                bookTitle = levels[0].index
                chapterLevel = next
            } else if isNamedPart || holdsChapters(levels, top, next) {
                chapterLevel = next
            }
        }

        var found: [Int: (kind: Kind, isOn: Bool)] = [:]
        var isInPart = false
        var hasBegun = false
        for (position, heading) in levels.enumerated() {
            let index = heading.index
            if index == bookTitle {
                found[index] = (.section(role: .titlePage, zone: .front, depth: 0), true)
                continue
            }
            let wording = Wording.role(of: drafts[index].block.plain)
            if heading.level < chapterLevel {
                // At the level of parts, but nothing in it: a prologue beside the parts.
                let next = position + 1 < levels.count ? levels[position + 1].level : heading.level
                let isPart = wording == .part || (next > heading.level && wording == nil)
                isInPart = isPart
                let zone = isPart ? .body : placement(of: wording, hasBegun, levels, position)
                found[index] = (.section(role: isPart ? .part : wording ?? .chapter, zone: zone, depth: 0), true)
                hasBegun = hasBegun || zone == .body
            } else if heading.level == chapterLevel {
                let zone = placement(of: wording, hasBegun, levels, position)
                let depth = isInPart && zone == .body && wording != .epilogue ? 1 : 0
                found[index] = (.section(role: wording ?? .chapter, zone: zone, depth: depth), true)
                hasBegun = hasBegun || zone == .body
            } else {
                // Deeper headings stay in the text. They could also be scenes with titles.
                found[index] = (.scene, false)
            }
        }
        return found
    }

    /// A level holds the one below it if most of its headings have several of those.
    private func holdsChapters(_ levels: [(index: Int, level: Int)], _ top: Int, _ next: Int) -> Bool {
        // A prologue or an epilogue beside the parts says nothing about them.
        func standsAlone(_ heading: (index: Int, level: Int)) -> Bool {
            guard heading.level == top, let role = Wording.role(of: drafts[heading.index].block.plain) else { return false }
            return role != .part && role != .chapter
        }
        var counts: [Int] = []
        var isInside = false
        for heading in levels {
            if heading.level == top {
                isInside = !standsAlone(heading)
                if isInside { counts.append(0) }
            } else if heading.level == next, isInside {
                counts[counts.count - 1] += 1
            }
        }
        guard !counts.isEmpty else { return false }
        // And if little is said before the first of them: a chapter with subheadings begins with text.
        var direct = 0
        for (position, heading) in levels.enumerated()
        where heading.level == top && position + 1 < levels.count && !standsAlone(heading) {
            let following = levels[position + 1]
            let between = drafts[(heading.index + 1)..<max(heading.index + 1, following.index)].count { !$0.isBlank }
            if following.level == next, between <= 1 { direct += 1 }
        }
        return counts.reduce(0, +) * 2 >= counts.count * 3 && direct * 2 >= counts.count
    }

    private func placement(
        of role: SectionRole?, _ hasBegun: Bool, _ levels: [(index: Int, level: Int)], _ position: Int
    ) -> OutlineZone {
        guard let role, Wording.aroundTheBook.contains(role) else { return .body }
        if !hasBegun { return .front }
        // Only at the end, after the last chapter.
        let restIsBack = levels[position...].allSatisfy { heading in
            Wording.role(of: drafts[heading.index].block.plain).map(Wording.aroundTheBook.contains) ?? false
        }
        return restIsBack ? .back : .body
    }

    /// "1", "2", "3" on lines of their own.
    private func countedLines() -> [Int] {
        var found: [Int] = []
        for (index, draft) in drafts.enumerated() where draft.role == .plain {
            let text = draft.block.plain.trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespaces))
            if text.count <= 3, let number = Int(text), number == found.count + 1 { found.append(index) }
        }
        return found.count >= 2 ? found : []
    }

    // MARK: Pages

    /// With no headings at all, new pages are the best clue there is, unless there are so many that they
    /// are simply the pages of a scan.
    private var pagesLookLikeChapters: Bool {
        let breaks = drafts.dropFirst().count { $0.startsPage }
        guard breaks > 0 else { return false }
        let letters = drafts.reduce(0) { $0 + $1.block.plain.utf16.count }
        return breaks < 4 || letters / (breaks + 1) > 2500
    }

    private func frontRole(at index: Int) -> SectionRole {
        if drafts[index].role == .title { return .titlePage }
        let end = drafts[(index + 1)...].firstIndex { $0.startsPage || $0.role.isHeading } ?? drafts.count
        let letters = drafts[index..<end].reduce(0) { $0 + $1.block.plain.utf16.count }
        return letters < 400 ? .dedication : .foreword
    }

    /// Text before the first heading: a title page, a dedication, or simply the beginning.
    private mutating func nameTheBeginning(_ firstSection: Int?) {
        guard let start = drafts.firstIndex(where: { !$0.isBlank }) else { return }
        if places.contains(where: { $0.paragraph <= start && $0.choice.isSection }) { return }
        if firstSection == nil, drafts[start].role == .title {
            // Only the name of the book stands apart from the text.
            insert(.section(role: .titlePage, zone: .front, depth: 0), at: start)
            let text = drafts.indices.first { index in
                index > start && !drafts[index].isBlank && ![.title, .subtitle].contains(drafts[index].role)
            }
            if let text, !places.contains(where: { (start + 1...text).contains($0.paragraph) && $0.choice.isSection }) {
                insert(.section(role: .chapter, zone: .body, depth: 0), at: text)
            }
            return
        }
        let kind: Kind
        if let firstSection, firstSection > start {
            kind = .section(role: frontRole(at: start), zone: .front, depth: 0)
        } else {
            kind = .section(role: .chapter, zone: .body, depth: 0)
        }
        insert(kind, at: start)
    }

    private mutating func insert(_ kind: Kind, at index: Int) {
        places.removeAll { $0.paragraph == index }
        places.insert(
            WordStructure.Place(paragraph: index, reasons: [], suggestion: kind, choice: kind, usesParagraphAsTitle: false),
            at: places.firstIndex { $0.paragraph > index } ?? places.count
        )
    }

    // MARK: Files made here

    /// These say where everything begins, so nothing is guessed. What was added since, in Word, still counts.
    private mutating func findMarked() -> WordStructure {
        var gaps: [Int: Int] = [:]
        var depth = 0
        var hasSection = false
        for (index, draft) in drafts.enumerated() {
            var mark: Mark?
            for candidate in draft.marks {
                if case .section = candidate { mark = candidate; break }
                if case .scene = candidate, mark == nil { mark = candidate }
            }
            if draft.marks.contains(.titles) { continue }
            if case .section(let zone, let own, let isTitled, let role) = mark {
                depth = own
                hasSection = true
                let kind = Kind.section(role: role == "other" ? .chapter : SectionRole(name: ExactString(role)), zone: zone, depth: own)
                // A title that was since turned into ordinary text is text.
                add(index, [.marked], kind, isOn: true, title: isTitled && draft.role.isHeading)
            } else if case .heading(let level) = draft.role, !draft.isBlank, level <= depth + 1 || !hasSection {
                let role = Wording.role(of: draft.block.plain) ?? .chapter
                depth = level - 1
                hasSection = true
                add(index, [.heading(style: draft.styleName, level: level)], .section(role: role, zone: .body, depth: depth), isOn: true, title: true)
            } else if mark == .scene {
                add(index, [.marked], .scene, isOn: true, title: draft.role == .sceneTitle)
            } else if draft.role == .sceneBreak {
                // The scene after it has a mark of its own, unless it was added in Word.
                let next = index + 1 < drafts.count ? drafts[index + 1].marks.contains(.scene) : true
                add(index, [.ornament(draft.block.plain)], .scene, isOn: !next, title: false)
            } else if draft.role == .sceneTitle {
                add(index, [.heading(style: draft.styleName, level: 3)], .scene, isOn: true, title: true)
            } else if draft.isRule || (draft.block.inlines.allSatisfy(\.isText) && Ornament.isOne(draft.block.plain.trimmingCharacters(in: .whitespaces))) {
                add(index, [draft.isRule ? .rule : .ornament(draft.block.plain)], .scene, isOn: false, title: false)
            } else if draft.isBlank, index > 0, !drafts[index - 1].isBlank {
                gaps[index] = 1
                add(index, [.blankLine], .scene, isOn: false, title: false)
            }
        }
        return WordStructure(places: places, blankLines: .keep, asksAboutBlankLines: false, usualGap: 0, gaps: gaps)
    }
}

extension StyleRole {
    var isHeading: Bool { if case .heading = self { true } else { false } }
}

/// Lines that hold nothing but a sign.
enum Ornament {
    private static let signs = Set("*#~•·●○◦◆◇◊■□▪▫★☆✦✧✱✲✳✴✵✶✷✸✹✺✻✼✽✾✿❀❁❂❃❉❊❋❖§¶†‡⁂⁎⁑⁕※☙❦❧❡∞∗∙⚜♦♢♥♡♣♠".unicodeScalars)
    private static let lines = Set("-–—_=".unicodeScalars)

    static func isOne(_ text: String) -> Bool {
        let scalars = text.unicodeScalars.filter { !$0.properties.isWhitespace && $0.value != 0xFE0E && $0.value != 0xFE0F }
        guard (1...30).contains(scalars.count) else { return false }
        // Three dots or a single dash can be a line of dialogue. Three dashes cannot.
        if scalars.allSatisfy({ lines.contains($0) }) { return scalars.count >= 3 }
        return scalars.contains { signs.contains($0) } && scalars.allSatisfy { signs.contains($0) || lines.contains($0) }
    }
}

/// Titles recognised by their words, for manuscripts written without heading styles.
/// Only a help: whatever is found is shown to the author first.
enum Wording {
    static let aroundTheBook: Set<SectionRole> = [.dedication, .epigraph, .foreword, .acknowledgements, .notes, .titlePage]

    private static let numbered: [String: SectionRole] = {
        var words: [String: SectionRole] = [:]
        for word in ["chapter", "capitolul", "capitol", "kapitel", "chapitre", "capítulo", "capitulo", "capitolo", "глава",
                     "розділ", "rozdział", "kapitola", "hoofdstuk", "kapittel", "luku", "fejezet", "bölüm", "κεφάλαιο", "פרק", "فصل", "الفصل"] {
            words[word] = .chapter
        }
        for word in ["part", "partea", "teil", "partie", "parte", "часть", "частина", "część", "část", "deel", "del", "osa", "rész",
                     "kısım", "μέρος", "חלק", "جزء", "الجزء", "book", "cartea", "buch", "livre", "libro", "livro", "книга"] {
            words[word] = .part
        }
        return words
    }()

    private static let named: [String: SectionRole] = {
        var words: [String: SectionRole] = [:]
        let all: [(SectionRole, [String])] = [
            (.prologue, ["prologue", "prolog", "prólogo", "prologo", "пролог", "πρόλογος", "proloog", "פרולוג"]),
            (.epilogue, ["epilogue", "epilog", "épilogue", "epílogo", "epilogo", "эпилог", "епілог", "επίλογος", "epiloog", "אפילוג"]),
            (.dedication, ["dedication", "dedicație", "widmung", "dédicace", "dedicatoria", "dedica", "посвящение", "dedykacja"]),
            (.epigraph, ["epigraph", "epigraf", "épigraphe", "epígrafe", "эпиграф"]),
            (.foreword, ["foreword", "preface", "introduction", "prefață", "introducere", "vorwort", "einleitung", "préface",
                         "avant-propos", "prefacio", "prefazione", "предисловие", "przedmowa", "voorwoord"]),
            (.acknowledgements, ["acknowledgements", "acknowledgments", "mulțumiri", "danksagung", "remerciements",
                                 "agradecimientos", "agradecimentos", "ringraziamenti", "благодарности", "podziękowania", "dankwoord"]),
            (.notes, ["notes", "note", "anmerkungen", "notas", "примечания"]),
        ]
        for (role, names) in all { for name in names { words[name] = role } }
        return words
    }()

    static func role(of line: String) -> SectionRole? {
        let text = line.replacingOccurrences(of: "\u{2028}", with: " ").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !text.isEmpty, text.count <= 80 else { return nil }
        if text.hasPrefix("第") {
            // Chinese and Japanese put the number in the middle.
            for (sign, role) in [("章", SectionRole.chapter), ("回", .chapter), ("部", .part), ("卷", .part)] {
                if let place = text.firstIndex(of: Character(sign)), text.distance(from: text.startIndex, to: place) <= 6 { return role }
            }
            return nil
        }
        let words = text.split { $0.isWhitespace || $0 == ":" || $0 == "." }.map(String.init)
        guard let first = words.first else { return nil }
        if let role = named[text.trimmingCharacters(in: .punctuationCharacters)] { return role }
        if let role = named[first], [.prologue, .epilogue].contains(role), text.dropFirst(first.count).first == ":" { return role }
        guard let role = numbered[first], words.count >= 2 else { return nil }
        if isNumber(words[1]) { return role }
        // "Chapter Twenty-One" and "Part Two: The Ledger", but not "Part of him wanted to stay."
        let name = text.prefix { !":.–—".contains($0) }
        guard name.split(whereSeparator: \.isWhitespace).count == 2 else { return nil }
        let hasTitle = name.count < text.count && name.count + 1 < text.count
        let isWhole = text.last?.isLetter == true
        return numberWords.contains(words[1]) || (role == .chapter && (hasTitle || isWhole)) ? role : nil
    }

    private static let numberWords: Set<String> = [
        "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "întâi", "întâia", "doua", "treia",
        "eins", "zwei", "drei", "un", "une", "deux", "trois", "première", "deuxième", "uno", "dos", "tres", "primera", "segunda",
        "первая", "вторая", "третья", "перша", "друга",
    ]

    private static func isNumber(_ word: String) -> Bool {
        let plain = word.trimmingCharacters(in: .punctuationCharacters)
        guard !plain.isEmpty else { return false }
        return plain.allSatisfy(\.isNumber) || plain.allSatisfy { "ivxlcdm".contains($0) }
    }
}
