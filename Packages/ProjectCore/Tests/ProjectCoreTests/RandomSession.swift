import AppKit
import ProjectFile
import ProjectModel
import ProjectText

/// One reproducible run of random editing. The seed decides everything, so a failing seed can be replayed.
///
/// After every step the result is checked against something that does not share the code being tested:
/// the plain text against ordinary string replacement, the view against an attributed string edited the
/// way AppKit edits it, and the files against the project they were written from.
struct RandomSession {
    struct Failure: Error, CustomStringConvertible {
        let seed: UInt64
        let step: Int
        let reason: String
        let log: [String]

        var description: String {
            """
            Seed \(seed) failed at step \(step): \(reason)
            Replay it with: PROJECT_SEED=\(seed) swift test --filter RandomEditTests
            Last steps:
            \(log.suffix(12).joined(separator: "\n"))
            """
        }
    }

    let seed: UInt64
    var random: RepeatableGenerator
    var ids: IdentityMaker
    var project: Project
    var history = ProjectHistory()
    var writing = WritingHistory()
    /// The writing history as it was before each step that can be undone.
    var writingBefore: [WritingHistory] = []
    /// Only the steps a program of an older minor version knows, exactly as it takes them.
    var minor = FormatVersion.current.minor
    var isOlder: Bool { minor < 1 }
    var clipboard = Fragment.nothing
    var pictures: [Data] = []
    /// PDFs, which only the pinboard shows.
    var pages: [Data] = []
    var step = 0
    var log: [String] = []
    /// How often each kind of step ran, so a test can prove none was forgotten.
    var counts: [String: Int] = [:]

    init(seed: UInt64) throws {
        self.seed = seed
        random = RepeatableGenerator(seed: seed)
        ids = IdentityMaker(RepeatableGenerator(seed: seed ^ 0x5EED_1D5))
        let form = ProjectForm.all[Int(seed % UInt64(ProjectForm.all.count))].id
        project = Project(id: ids.make(), title: ExactString("Random \(seed)"), form: form)
        for _ in 0..<2 {
            let section = try project.addSection(role: ProjectForm.named(form).bodyRoles[0], ids: &ids)
            for _ in 0..<3 { try project.type(words() + "\n", replacing: 0..<0, in: section, ids: &ids) }
        }
        // A session is too short to gather people and places of its own to join and nest.
        for finding in [.person, .person, .place, .place] as [Finding] {
            project.addItem(ExactString(words()), foundAs: finding, in: project.worlds[0].id, ids: &ids)
        }
        // The others begin without a pinboard.
        if seed % 2 == 0 {
            for _ in 0..<4 { project.addPin(.note(ExactString(words())), at: anyPlace(), belongingTo: [.item(pick(project.items).id)], ids: &ids) }
            let pins = project.board?.pins.map(\.id) ?? []
            for (one, other) in zip(pins, pins.dropFirst()) { try project.tiePins(one, other, ids: &ids) }
        }
    }

    /// Goes on with a project that already exists, the way a program that knows only an older minor version would.
    init(seed: UInt64, knowing minor: Int, with project: Project) throws {
        try self.init(seed: seed)
        self.project = project
        self.minor = minor
    }

    // MARK: Choices

    mutating func number(_ range: Range<Int>) -> Int { Int.random(in: range, using: &random) }
    mutating func chance(_ percent: Int) -> Bool { number(0..<100) < percent }
    mutating func pick<Item>(_ items: [Item]) -> Item { items[number(0..<items.count)] }

    static let snippets: [String] = [
        "a", " ", "The ferry was late. ", "Marrow", "’s", "“Go,” she said.", "—", "\t", "  ",
        // The same letter, written as one character and as two.
        "é", "e\u{301}", "Å", "A\u{30A}", "\u{212B}", "ș", "s\u{326}", "\u{1112}\u{1161}\u{11AB}", "한",
        // Accents alone, so they land on whatever is before them.
        "\u{301}", "\u{308}\u{323}", "\u{20DD}",
        "👩🏽‍🚀", "👨‍👩‍👧‍👦", "🇷🇴", "🏴\u{E0067}\u{E0062}\u{E0073}\u{E0063}\u{E0074}\u{E007F}", "🦦", "\u{200D}", "\u{FE0F}", "🏽", "𝔘𝔫𝔡", "𠮷",
        "שלום עולם", "مرحبا بالعالم", "\u{200F}", "\u{202E}abc\u{202C}", "\u{2067}ודא\u{2069}", "بِسْمِ",
        "Ильза", "Δοκιμή", "東京の夜", "नमस्ते", "ไทยแลนด์", "ქართული", "Ngữ",
        "\u{2028}", "\u{00A0}", "\u{200B}", "\u{FEFF}", "\u{85}", "\u{0B}", "\u{0}", "\u{1}", "\u{7F}", "\u{FFFD}",
        // The stand-in character, pasted as ordinary text.
        "\u{FFFC}",
        "\"quoted\" \\ {\"text\": null}", "</w:t> & <b>", "\\u00e9", "%@ %d",
    ]

    mutating func words() -> String { (0..<number(1..<5)).map { _ in pick(Self.snippets) }.joined() }

    mutating func typedText() -> String {
        var text = words()
        if chance(20) { text += pick(["\n", "\r\n", "\r", "\u{2029}", "\n\n", "\n\r"]) + words() }
        return text
    }

    mutating func anySection() -> ProjectSection {
        let all = project.outline.all.compactMap { project.sections[$0] }
        return pick(all)
    }

    mutating func anyPosition(in section: ProjectSection) -> Int { section.safePosition(number(0..<section.length)) }

    mutating func anyRange(in section: ProjectSection) -> Range<Int> {
        let start = anyPosition(in: section)
        let reach = chance(70) ? 12 : section.length
        let end = section.safePosition(start + number(0..<(reach + 1)))
        return min(start, end)..<max(start, end)
    }

    mutating func caretOrRange(in section: ProjectSection, caret percent: Int) -> Range<Int> {
        if chance(percent) {
            let caret = anyPosition(in: section)
            return caret..<caret
        }
        return anyRange(in: section)
    }

    mutating func anyMarks() -> Marks {
        var marks = Marks.none
        if chance(60) { marks.styles.insert(pick([.emphasis, .strong, .smallCaps, .underline, "shimmer"])) }
        if chance(30) { marks.language = pick(["ro", "ru", "he", "ja"]) }
        if chance(15) { marks.link = pick(["https://example.com/é", "https://example.com/e\u{301}"]) }
        if chance(5) { marks.extras["glow"] = .number("1.50") }
        return marks
    }

    mutating func element() throws -> Inline {
        switch number(0..<5) {
        case 0, 1:
            let paragraphs = (0..<number(1..<3)).map { _ in
                TextBlock(header: BlockHeader(id: ids.make()), inlines: [.text(ExactString(words()), anyMarks())])
            }
            return .footnote(Footnote(id: ids.make(), content: paragraphs))
        case 2, 3:
            let data = smallPicture(number(0..<6))
            pictures.append(data)
            guard let name = AssetName(data: data, fileExtension: "png") else { throw CocoaError(.featureUnsupported) }
            let caption = chance(50) ? [TextBlock(id: ids.make(), text: ExactString(words()))] : []
            return .picture(Picture(
                id: ids.make(), asset: name, placement: pick([.inText, .fullPage, .ornament, "pop-up"]),
                alternativeText: ExactString(words()), caption: caption
            ))
        default:
            let id: PictureID = ids.make()
            var object = JSONObject()
            object["element"] = "music"
            object["id"] = .string(ExactString(id.description))
            object["bars"] = .array([.number("4"), .number("1.250"), .null])
            return .unknown(object)
        }
    }
}

// MARK: - Steps

extension RandomSession {
    /// Runs one random step and checks everything about it.
    mutating func advance() throws {
        step += 1
        let before = project
        // Redo is only possible right after undo, so it needs a push to happen at all.
        let roll = !history.future.isEmpty && chance(35) ? 99 : number(0..<100)
        switch roll {
        case 22..<26 where minor >= 3, 94..<96 where minor >= 3: try changeBoard()
        case 0..<26: try replaceText()
        case 26..<34: try deleteText()
        case 34..<40: try cutText()
        case 40..<45: try copyText()
        case 45..<55: try pasteText()
        case 55..<62: try insertElement()
        case 62..<68: try markText()
        case 68..<76: try changeScenes()
        case 76..<83: try changeSections()
        case 88..<94 where !isOlder: try changePlans()
        case 83..<92: try changeStory()
        default: try travel()
        }
        // As ProjectSession does after every change.
        if minor >= 3, log.last?.hasPrefix("undo") != true, log.last?.hasPrefix("redo") != true { project.keepNamesOfGone(since: before) }
        if project != before, log.last?.hasPrefix("undo") != true, log.last?.hasPrefix("redo") != true {
            try record(before: before)
        }
        try checkBoard(before: before)
        let problems = project.problems()
        if !problems.isEmpty { throw failure(problems.joined(separator: "; ")) }
        try checkViews()
        if step % 5 == 0 {
            let (read, notices) = try project.throughFiles()
            if read != project { throw failure("the files read back differently") }
            if !notices.isEmpty { throw failure("the files read back with notices: \(notices)") }
        }
    }

    /// Makes the change one undo and counts it if it was writing, as the app does.
    private mutating func record(before: Project) throws {
        let isWriting = ["type ", "delete "].contains { log.last?.hasPrefix($0) == true }
        if isWriting, !isOlder, history.past.last?.written != nil, history.future.isEmpty, chance(30) {
            history.extendLatest(after: nil)
        } else {
            history.record(log.last ?? "", before: before)
            writingBefore.append(writing)
        }
        guard isWriting, !isOlder else { return }
        let old = writing
        history.countLatest(in: &writing, now: project, on: pick(["2030-12-31", "2031-01-01", "2031-01-02"]))
        for (id, section) in project.sections {
            let grown = section.wordCount - (before.sections[id]?.wordCount ?? 0)
            let was = old.words(in: id), now = writing.words(in: id)
            if (now.added - now.removed) - (was.added - was.removed) != grown {
                throw failure("the history counted something other than the \(grown) words that came or went")
            }
        }
    }

    func failure(_ reason: String) -> Failure { Failure(seed: seed, step: step, reason: reason, log: log) }

    mutating func note(_ kind: String, _ detail: String = "") {
        counts[kind, default: 0] += 1
        log.append("\(kind) \(detail.debugDescription)")
    }

    /// The step chosen could not be done here, so it must not count as tested.
    mutating func skipped(_ kind: String) { counts[kind, default: 0] -= 1 }

    /// Replaces text and compares with three independent ways of doing the same.
    mutating func change(
        _ range: Range<Int>, in old: ProjectSection, inserting fragment: Fragment, mayDropScenes: Bool = false,
        _ body: (inout Project, inout IdentityMaker) throws -> Void
    ) throws {
        // Passages the edit does not touch must still read the same afterwards.
        let untouched = project.decisions.flatMap(\.passages).filter { passage in
            guard project.stillReads(passage), !passage.range.isEmpty else { return false }
            // A passage in a footnote or caption goes with the one character that stands for it.
            let inside = old.element(holding: passage.block).map { $0..<($0 + 1) }
            let own = old.position(of: passage.block).map { $0 + passage.range.lowerBound..<$0 + passage.range.upperBound }
            guard let place = own ?? inside else { return true }
            let low = place.lowerBound, high = place.upperBound
            return high <= range.lowerBound || low >= range.upperBound
        }.map(\.quote)
        let records = project.sceneRecords

        try body(&project, &ids)

        guard let new = project.sections[old.id] else { throw failure("the section is gone") }
        let inserted = fragment.lines
            .map { TextBlock(header: BlockHeader(id: BlockID(UUID())), inlines: $0.inlines).plainText }
            .joined(separator: "\n")
        let expected = NSMutableString(string: old.plainText)
        expected.replaceCharacters(in: NSRange(range), with: inserted)
        if !sameBytes(expected as String, new.plainText) {
            throw failure("expected \((expected as String).debugDescription), got \(new.plainText.debugDescription)")
        }
        if !mayDropScenes, !records.isSubset(of: project.sceneRecords) { throw failure("a scene's title or note was lost") }
        var remaining = project.decisions.flatMap(\.passages).filter { project.stillReads($0) }.map(\.quote)
        for quote in untouched {
            guard let index = remaining.firstIndex(of: quote) else { throw failure("a decision lost its words: \(quote)") }
            remaining.remove(at: index)
        }

        // The way AppKit does it: replace in the attributed string, then read all of it.
        let view = NSMutableAttributedString(attributedString: SectionText.render(old))
        view.replaceCharacters(in: NSRange(range), with: SectionText.render(fragment))
        if !sameBytes(view.string, new.plainText) { throw failure("the view and the model hold different text") }
        var viewIDs = IdentityMaker(RepeatableGenerator(seed: seed ^ UInt64(step)))
        var other = project
        other.sections[old.id] = old
        let elsewhere = Set(other.collectIdentities(excluding: old.id))
        let reading = SectionText.read(view, into: old, elsewhere: elsewhere, ids: &viewIDs)
        if reading.brokenCharacters != 0 { throw failure("the view held broken characters") }
        if reading.section.shape != new.shape { throw failure("the view and the model hold different marks or elements") }
        other.sections[old.id] = reading.section
        let problems = other.problems()
        if !problems.isEmpty { throw failure("after reading the view: \(problems.joined(separator: "; "))") }
        if !Set(old.recordList).isSubset(of: reading.section.recordList) {
            throw failure("reading the view lost a scene's title or note")
        }
    }

    mutating func replaceText() throws {
        let section = anySection()
        let range = caretOrRange(in: section, caret: 75)
        let text = typedText()
        note("type", "\(range) \(text)")
        let start = section.location(at: range.lowerBound)
        let marks = section.block(start.block)?.marks(before: start.offset) ?? .none
        try change(range, in: section, inserting: Fragment(plain: text, marks: marks)) { project, ids in
            try project.type(text, replacing: range, in: section.id, ids: &ids)
        }
    }

    mutating func deleteText() throws {
        let section = anySection()
        let range = anyRange(in: section)
        note("delete", "\(range)")
        try change(range, in: section, inserting: .nothing) { project, ids in
            try project.type("", replacing: range, in: section.id, ids: &ids)
        }
    }

    mutating func cutText() throws {
        let section = anySection()
        let range = anyRange(in: section)
        if project.sections.count < 10, chance(25), project.canSetLoose(range, in: section.id) { return try setLoose(range, in: section) }
        note("cut", "\(range)")
        var taken = Fragment.nothing
        try change(range, in: section, inserting: .nothing, mayDropScenes: true) { project, ids in
            taken = try project.cut(range, in: section.id, ids: &ids)
        }
        clipboard = taken
    }

    private mutating func setLoose(_ range: Range<Int>, in section: ProjectSection) throws {
        note("set loose", "\(range)")
        func letters() -> [UInt16: Int] {
            project.sections.values.flatMap(\.blocks).flatMap { $0.plainText.utf16 }
                .filter { Unicode.Scalar($0)?.properties.isWhitespace != true }.reduce(into: [:]) { $0[$1, default: 0] += 1 }
        }
        /// Footnotes and pictures, with their identities.
        func elements() -> Set<Inline> {
            Set(project.sections.values.flatMap(\.blocks).flatMap(\.inlines).filter { if case .text = $0 { false } else { true } })
        }
        let before = letters(), records = project.sceneRecords, things = elements()
        let result = try project.setLoose(range, in: section.id, ids: &ids)
        if letters() != before { throw failure("setting words loose changed them") }
        if !records.isSubset(of: project.sceneRecords) { throw failure("setting words loose lost a title or note") }
        if elements() != things { throw failure("setting words loose changed a footnote or picture") }
        if result.holders.contains(where: { project.sections[$0]?.looseScene == nil }) { throw failure("a loose scene is none") }
        if result.caret >= project.sections[section.id]?.length ?? 0 { throw failure("the caret is outside") }
    }

    mutating func copyText() throws {
        let section = anySection()
        let range = anyRange(in: section)
        note("copy", "\(range)")
        clipboard = try project.copy(range, in: section.id)
        // Through the clipboard, the way another window would get it.
        let read = try Fragment(json: JSON(data: clipboard.json.data), place: "clipboard")
        if read != clipboard { throw failure("the clipboard read back differently") }
    }

    mutating func pasteText() throws {
        let section = anySection()
        let range = caretOrRange(in: section, caret: 70)
        note("paste", "\(range) \(clipboard.lines.count) lines")
        var fragment = clipboard
        if chance(15) {
            let elsewhere: ProjectID = ids.make()
            if !isOlder { fragment.origin = elsewhere }
        }
        try change(range, in: section, inserting: fragment) { project, ids in
            try project.paste(fragment, replacing: range, in: section.id, ids: &ids)
        }
    }

    mutating func insertElement() throws {
        let section = anySection()
        let position = anyPosition(in: section)
        note("element", "\(position)")
        let fragment = Fragment(origin: project.id, lines: [.init(inlines: [try element()])])
        try change(position..<position, in: section, inserting: fragment) { project, ids in
            try project.paste(fragment, replacing: position..<position, in: section.id, ids: &ids)
        }
    }

    mutating func markText() throws {
        let section = anySection()
        if chance(60) {
            let range = anyRange(in: section), new = anyMarks()
            note("mark", "\(range)")
            try project.mark(range, in: section.id) { $0 = new }
        } else {
            let block = pick(section.blocks)
            let kind: BlockKind = pick([.paragraph, .heading, .verse, .cue, .letter, "marginal-note"])
            let language: LanguageTag? = chance(30) ? pick(["he", "ro"]) : nil
            note("kind of paragraph", "\(kind)")
            try project.updateBlock(block.id, in: section.id) { header in
                header.kind = kind
                header.language = language
                header.level = kind == .heading ? 2 : nil
            }
        }
        if project.sections[section.id]?.plainText.utf8.elementsEqual(section.plainText.utf8) != true {
            throw failure("marking changed the text")
        }
    }

    mutating func changeScenes() throws {
        let section = anySection()
        let records = project.sceneRecords
        let text = totalText()
        guard let scene = section.scenes.isEmpty ? nil : pick(section.scenes) else {
            note("split scene")
            try project.splitScene(at: anyPosition(in: section), in: section.id, ids: &ids)
            return
        }
        switch number(0..<6) {
        case 0, 1:
            note("split scene")
            try project.splitScene(at: anyPosition(in: section), in: section.id, ids: &ids)
            if !records.isSubset(of: project.sceneRecords) { throw failure("splitting lost a title or note") }
        case 2:
            note("join scene")
            try project.joinSceneToPrevious(scene.id)
            if !records.isSubset(of: project.sceneRecords) { throw failure("joining lost a title or note") }
            if totalText() != text { throw failure("joining scenes changed the text") }
        case 3:
            note("move scene")
            try project.moveScene(scene.id, to: anySection().id, at: number(0..<4), ids: &ids)
            if project.sceneRecords != records { throw failure("moving changed a title or note") }
        case 4:
            note("describe scene")
            let title = ExactString(words()), remark = ExactString(words())
            try project.updateScene(scene.id) { $0.title = title; $0.note = remark }
        default:
            note("duplicate scene")
            try project.duplicateScene(scene.id, ids: &ids)
        }
    }

    /// Every paragraph with text, in no particular order.
    func totalText() -> [ExactString: Int] {
        project.sections.values.flatMap(\.blocks).filter { $0.length > 0 }
            .reduce(into: [:]) { $0[ExactString($1.plainText), default: 0] += 1 }
    }

    mutating func changeSections() throws {
        let section = anySection()
        let text = totalText()
        switch number(0..<7) {
        case 0:
            note("add section")
            try project.addSection(
                role: pick([.chapter, .part, .poem]), title: ExactString(words()),
                in: pick(OutlineZone.allCases), inside: chance(30) ? section.id : nil, ids: &ids
            )
        case 1:
            note("split section")
            try project.splitSection(section.id, at: anyPosition(in: section), ids: &ids)
        case 2:
            note("join section")
            do {
                try project.joinSectionToPrevious(section.id, ids: &ids)
            } catch EditError.nothingBefore, EditError.differentWorlds {
                if project.sections[section.id] != section { throw failure("a refused join changed something") }
                return skipped("join section")
            }
            if totalText() != text { throw failure("joining sections changed the text") }
        case 3:
            note("move section")
            let target = anySection().id
            do {
                try project.moveSection(section.id, to: pick(OutlineZone.allCases), inside: chance(40) ? target : nil, at: number(0..<3))
            } catch EditError.wouldContainItself {
                return skipped("move section")
            }
            if totalText() != text { throw failure("moving a section changed the text") }
        case 4 where project.sections.count < 8:
            note("duplicate section")
            try project.duplicateSection(section.id, ids: &ids)
        case 5 where project.sections.count > 2:
            note("delete section")
            try project.deleteSection(section.id)
        default:
            note("describe section")
            let language: LanguageTag? = pick([nil, "ro", "he"])
            let title = ExactString(words())
            try project.updateSection(section.id) { $0.title = title; $0.language = language }
        }
    }

    mutating func changeStory() throws {
        let items = project.items
        switch number(0..<10) {
        case 0, 1:
            note("add item")
            project.addItem(ExactString(words()), foundAs: chance(80) ? pick([.person, .place, .openQuestion]) : nil,
                            in: pick(project.worlds).id, ids: &ids)
        case 2 where items.count > 1:
            note("join items")
            let first = pick(items)
            let others = items.filter { $0.id != first.id && $0.world == first.world }
            guard !others.isEmpty else { return skipped("join items") }
            let second = pick(others)
            let hadKind = [first, second].contains { item in
                item.allIDs.contains { id in project.kindAssignments.contains { $0.subject == .item(id) } }
            }
            try project.joinItems(first.id, second.id)
            if project.item(second.id)?.id != first.id { throw failure("a joined item leads nowhere") }
            if hadKind {
                let choice = project.kind(of: .item(first.id), finding: .person)?.id
                if choice != project.kind(of: .item(first.id), finding: .place)?.id {
                    throw failure("joining items lost the author's kind")
                }
            }
        case 3 where items.count > 1:
            note("nest item")
            do {
                try project.setContainer(pick(items).id, within: pick(items).id)
            } catch is EditError {
                return skipped("nest item")
            }
        case 4:
            note("add kind")
            project.addKind(
                name: ExactString(words()), icon: pick(["star", "key", "icon-from-later"]),
                color: pick([.palette("sky"), .custom(.init(red: 1, green: 200, blue: 0)), .unknown(["later"])]), ids: &ids
            )
        case 5:
            note("change kind")
            let name = ExactString(words())
            let assignments = project.kindAssignments
            try project.updateKind(pick(project.kinds).id) { $0.name = name; $0.color = .palette("rose") }
            if project.kindAssignments != assignments { throw failure("changing a kind touched its cards") }
        case 6:
            note("remove kind")
            let removed = pick(project.kinds), replacement = pick(project.kinds)
            let assigned = project.kindAssignments.map(\.subject)
            let used = assigned.filter { project.kind(of: $0)?.id == removed.id }
            do {
                try project.removeKind(removed.id, replacement: replacement.id)
            } catch EditError.replacementNeeded {
                return skipped("remove kind")
            }
            if project.kindAssignments.map(\.subject) != assigned || project.items != items {
                throw failure("removing a kind removed a card")
            }
            if used.contains(where: { project.kind(of: $0)?.id != replacement.id }) {
                throw failure("removing a kind left a card without its replacement")
            }
        case 7, 8:
            note("assign kind")
            let kind = pick(project.kinds).id
            let subject: Subject
            if !items.isEmpty, chance(70) {
                subject = .item(pick(items).id)
            } else {
                subject = .section(anySection().id)
            }
            try project.assignKind(kind, to: subject)
            for finding in [nil, .person, .place, "later"] as [Finding?]
            where project.kind(of: subject, finding: finding)?.id != kind {
                throw failure("a reading won over the author's kind")
            }
        default:
            note("decide")
            let section = anySection()
            let block = pick(isOlder ? section.blocks : section.blocks.flatMap(\.withInner))
            guard block.length > 0 else { return skipped("decide") }
            let low = block.aligned(number(0..<block.length))
            let high = block.aligned(number(low..<(block.length + 1)))
            guard let passage = project.passage(in: block.id, low..<max(low, high)) else { throw failure("no passage") }
            if !project.stillReads(passage) { throw failure("a new passage does not read as itself") }
            project.addDecision(pick([.onPurpose, .missed]), about: [.section(section.id)], passages: [passage], ids: &ids)
        }
    }

    /// Everything format 1.1 added.
    mutating func changePlans() throws {
        let section = anySection()
        let subject = section.scenes.isEmpty || chance(30) ? Subject.section(section.id) : .scene(pick(section.scenes).id)
        let label = project.labels.isEmpty ? nil : pick(project.labels)
        switch number(0..<9) {
        case 0:
            note("add label")
            project.addLabel(name: ExactString(words()), color: pick([.palette("sky"), .unknown(["later"])]), at: number(0..<3), ids: &ids)
        case 1:
            note("change label")
            guard let label else { return skipped("change label") }
            let name = ExactString(words())
            try project.updateLabel(label.id) { $0.name = name; $0.color = .custom(.init(red: 9, green: 8, blue: 7)) }
            try project.moveLabel(label.id, to: number(0..<4))
        case 2:
            note("remove label")
            guard let label else { return skipped("remove label") }
            try project.removeLabel(label.id)
            let mark = Data(label.id.description.utf8)
            if ProjectParts.encode(project).values.contains(where: { $0.data.range(of: mark) != nil }) {
                throw failure("a removed label is still somewhere")
            }
        case 3, 4:
            note("label")
            let chosen = chance(20) ? nil : label?.id
            try project.setLabel(chosen, of: subject)
            if project.label(of: subject)?.id != chosen { throw failure("the label is not the chosen one") }
        case 5:
            note("target")
            let target: Int? = pick([nil, 0, -5, 1200])
            try project.updateSection(section.id) { $0.wordTarget = target }
            if let scene = section.scenes.first { try project.updateScene(scene.id) { $0.wordTarget = target } }
            project.wordTarget = pick([nil, 80_000])
            project.dayTarget = pick([nil, 500])
            let plan: PagePlan? = pick([nil, PagePlan(kind: .book, size: .a5), PagePlan(kind: "scroll", size: nil)])
            // Everything format 1.3 added here. The pinboard has steps of its own.
            if minor >= 3 { project.pages = plan }
        case 6, 7:
            note("answer")
            let names = (0..<number(1..<3)).map { _ in ExactString(pick(["Marrow", "ferry", words()])) }
            let kind: Decision.Kind = pick([.sameThing, .onlyOne, .inside, "unheard-of"])
            let world = pick(project.worlds).id
            // Everything format 1.2 added.
            if minor >= 2, chance(50) {
                let block = pick(section.blocks)
                guard let passage = project.passage(in: block.id, 0..<block.length) else { throw failure("no passage") }
                project.addDecision(
                    pick([.later, .neverAsk, .born, .fact, .notAbout]), about: [.item(ids.make())], passages: [passage],
                    answer: ExactString(words()), names: names, in: world, comesBack: pick([nil, "2031-04-02"]), isReal: chance(50), ids: &ids
                )
            } else {
                project.addDecision(kind, answer: ExactString(words()), names: names, in: world, ids: &ids)
            }
        default:
            let old = pick(["Marrow", "ferry"])
            if minor >= 3, chance(50) {
                try nameThread(old)
                project.addLabel(name: ExactString("\(old)’s week"), color: .palette("sky"), ids: &ids)
            }
            note("rename")
            try rename(old, to: pick(["Korv", "a longer boat"]))
        }
    }

    /// Every place these words are written, in the text, titles, notes, items and answers.
    private func places(of old: String) -> [Project.NameChange] {
        project.texts.compactMap { text in
            // An older program sees no pinboard, and one before that no labels.
            switch text.place {
            case .pinnedNote where minor < 3, .pinnedThread where minor < 3, .labelName where isOlder: return nil
            default: break
            }
            let words = text.text.string as NSString
            var parts: [Project.NameChange.Part] = [], from = 0
            while true {
                let range = words.range(of: old, options: .literal, range: NSRange(location: from, length: words.length - from))
                guard range.location != NSNotFound else { break }
                from = range.location + range.length
                parts.append(.init(range.location..<from, ""))
            }
            return parts.isEmpty ? nil : .init(text.place, was: text.text, parts: parts)
        }
    }

    private func renaming(_ old: String, to new: String) -> [Project.NameChange] {
        places(of: old).map { change in
            .init(change.place, was: change.was, parts: change.parts.map { .init($0.range, ExactString(new)) })
        }
    }

    mutating func rename(_ old: String, to new: String) throws {
        let before = project, isNew = places(of: new).isEmpty, changes = renaming(old, to: new)
        // A decision goes on reading true unless only part of a renamed word was in it.
        let holding = project.decisions.filter { decision in
            decision.passages.contains { passage in
                guard project.stillReads(passage), !passage.range.isEmpty else { return false }
                return changes.filter { $0.place == .block(passage.block) }.flatMap(\.parts).allSatisfy { part in
                    !part.range.overlaps(passage.range)
                        || (passage.range.lowerBound <= part.range.lowerBound && passage.range.upperBound >= part.range.upperBound)
                }
            }
        }.map(\.id)
        // Marks that change in the middle of the word can't come back, because the new word has other letters.
        let hasWholeMarks = changes.allSatisfy { change in
            guard case .block(let id) = change.place else { return true }
            let block = project.sections.values.lazy.flatMap(\.blocks).compactMap { $0.paragraph(id) }.first!
            return change.parts.allSatisfy { block.slice($0.range).count == 1 }
        }
        try project.rename(changes)
        guard places(of: old).isEmpty || new.contains(old) else { throw failure("a rename left a name behind") }
        // An older program changes nothing on a pinboard.
        let board = minor < 3 ? before.board : before.board?.renamed(old, to: new)
        if project.board?.withoutNames != board?.withoutNames { throw failure("a rename did something else to the pinboard") }
        if project.board?.threads != before.board?.threads { counts["rename thread", default: 0] += 1 }
        let labels = before.labels.map { label in
            var label = label
            if !isOlder { label.name = ExactString(label.name.string.replacingOccurrences(of: old, with: new, options: .literal)) }
            return label
        }
        if project.labels != labels { throw failure("a rename did something else to the labels") }
        if labels != before.labels { counts["rename label", default: 0] += 1 }
        for (was, now) in zip(before.decisions, project.decisions) {
            if now.id != was.id || now.names.map(\.string) != was.names.map({ $0.string.replacingOccurrences(of: old, with: new, options: .literal) }) {
                throw failure("a rename did not reach the author's answers")
            }
            if holding.contains(now.id), !now.passages.allSatisfy(project.stillReads) { throw failure("a decision lost its words to a rename") }
        }
        if isNew, hasWholeMarks, new.utf16.count >= old.utf16.count {
            let there = project
            try project.rename(renaming(new, to: old))
            if project != before { throw failure("renaming there and back is not where it began") }
            project = there
        }
        if let stale = changes.first, project != before {
            let now = project
            guard (try? project.rename([stale])) == nil, project == now else { throw failure("an old plan changed new text") }
        }
    }

    mutating func travel() throws {
        let current = project, currentWriting = writing
        if history.future.isEmpty || chance(40) {
            guard var expected = history.past.last?.project else { return }
            // Undo takes the pins away and not the place for them.
            expected.keepBoardPlace(of: current)
            note("undo", history.past.last?.name ?? "")
            _ = history.undo(&project, writing: &writing)
            if project != expected { throw failure("undo did not bring back the project") }
            if writing != writingBefore.removeLast() { throw failure("undo left the wrong writing history") }
            var again = project, copy = history, writingAgain = writing
            _ = copy.redo(&again, writing: &writingAgain)
            if again != current { throw failure("redo did not bring back the change") }
            if writingAgain != currentWriting { throw failure("redo did not count the writing again") }
        } else {
            guard !history.future.isEmpty else { return }
            note("redo")
            writingBefore.append(writing)
            _ = history.redo(&project, writing: &writing)
        }
    }

    /// Every section, as attributed text and back, with and without the model's help.
    mutating func checkViews() throws {
        for section in project.sections.values {
            let view = SectionText.render(section) { header, marks in
                // Looks that change from run to run, which reading must ignore.
                [.kern: Double(marks.styles.count), .baselineOffset: header.kind == .heading ? 2.0 : 0.0]
            }
            if !sameBytes(view.string, section.plainText) { throw failure("the view shows different text") }
            var unused = IdentityMaker(RepeatableGenerator(seed: 0))
            let alone = SectionText.read(view, into: section.emptied, ids: &unused)
            if alone.section != section { throw failure("the attributed text alone does not rebuild the section") }
            let helped = SectionText.read(view, into: section, ids: &unused)
            if helped.section != section { throw failure("the attributed text does not read back as the section") }
        }
    }
}

extension TextBlock {
    /// The block and every paragraph inside its footnotes and captions.
    var withInner: [TextBlock] {
        [self] + inlines.flatMap { inline -> [TextBlock] in
            switch inline {
            case .footnote(let footnote): footnote.content.flatMap(\.withInner)
            case .picture(let picture): picture.caption.flatMap(\.withInner)
            case .text, .unknown: []
            }
        }
    }
}

extension ProjectSection {
    /// Words, styles, links and elements by paragraph, leaving out identities, scenes and language marks,
    /// which the model settles by its own rules.
    var shape: [[Inline]] {
        blocks.map { block in
            let plain = block.inlines.map { inline -> Inline in
                switch inline {
                case .text(let text, var marks):
                    marks.language = nil
                    return .text(text, marks)
                case .footnote(let footnote):
                    return .unknown(JSONObject(uncheckedMembers: [
                        .init(key: "footnote", value: .array(footnote.content.map { .string(ExactString($0.plainText)) })),
                    ]))
                case .picture(let picture):
                    return .unknown(JSONObject(uncheckedMembers: [
                        .init(key: "picture", value: .string(ExactString(picture.asset.description))),
                    ]))
                case .unknown(var object):
                    object["id"] = nil
                    return .unknown(object)
                }
            }
            return TextBlock(header: BlockHeader(id: block.id), inlines: plain).inlines
        }
    }

    /// Where the footnote or picture stands that holds this paragraph.
    func element(holding id: BlockID) -> Int? {
        for block in blocks {
            var offset = position(of: block.id) ?? 0
            for inline in block.inlines {
                let alone = TextBlock(header: BlockHeader(id: block.id), inlines: [inline])
                if alone.withInner.dropFirst().contains(where: { $0.id == id }) { return offset }
                offset += inline.length
            }
        }
        return nil
    }

    var recordList: [SceneRecord] { header.absorbedScenes + scenes.flatMap(\.header.allRecords) }
}
