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
    var clipboard = Fragment.nothing
    var pictures: [Data] = []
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
        case 0..<26: try replaceText()
        case 26..<34: try deleteText()
        case 34..<40: try cutText()
        case 40..<45: try copyText()
        case 45..<55: try pasteText()
        case 55..<62: try insertElement()
        case 62..<68: try markText()
        case 68..<76: try changeScenes()
        case 76..<83: try changeSections()
        case 83..<92: try changeStory()
        default: try travel()
        }
        if project != before, log.last?.hasPrefix("undo") != true, log.last?.hasPrefix("redo") != true {
            history.record(log.last ?? "", before: before)
        }
        let problems = project.problems()
        if !problems.isEmpty { throw failure(problems.joined(separator: "; ")) }
        try checkViews()
        if step % 5 == 0 {
            let (read, notices) = try project.throughFiles()
            if read != project { throw failure("the files read back differently") }
            if !notices.isEmpty { throw failure("the files read back with notices: \(notices)") }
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
            guard let start = old.position(of: passage.block) else { return true }
            let low = start + passage.range.lowerBound, high = start + passage.range.upperBound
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
        note("cut", "\(range)")
        var taken = Fragment.nothing
        try change(range, in: section, inserting: .nothing, mayDropScenes: true) { project, ids in
            taken = try project.cut(range, in: section.id, ids: &ids)
        }
        clipboard = taken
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
        if chance(15) { fragment.origin = ids.make() }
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
            let block = pick(section.blocks)
            guard block.length > 0 else { return skipped("decide") }
            let low = block.aligned(number(0..<block.length))
            let high = block.aligned(number(low..<(block.length + 1)))
            guard let passage = project.passage(in: block.id, low..<max(low, high)) else { throw failure("no passage") }
            if !project.stillReads(passage) { throw failure("a new passage does not read as itself") }
            project.addDecision(pick([.onPurpose, .missed]), about: [.section(section.id)], passages: [passage], ids: &ids)
        }
    }

    mutating func travel() throws {
        let current = project
        if history.future.isEmpty || chance(40) {
            guard let expected = history.past.last?.project else { return }
            note("undo", history.past.last?.name ?? "")
            _ = history.undo(&project)
            if project != expected { throw failure("undo did not bring back the project") }
            var again = project, copy = history
            _ = copy.redo(&again)
            if again != current { throw failure("redo did not bring back the change") }
        } else {
            guard !history.future.isEmpty else { return }
            note("redo")
            _ = history.redo(&project)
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

    var recordList: [SceneRecord] { header.absorbedScenes + scenes.flatMap(\.header.allRecords) }
}
