import Foundation
import ProjectModel

/// A made-up project holding every combination an export has to carry. All words were invented or are nonsense.
struct RandomProject {
    var dice: Dice
    private var ids: IdentityMaker
    private(set) var pictures: [AssetName: Data] = [:]
    private(set) var seen: [String: Int] = [:]

    init(seed: UInt64) {
        dice = Dice(seed)
        ids = .repeatable(seed &+ 1_000_003)
    }

    private mutating func saw(_ thing: String) { seen[thing, default: 0] += 1 }

    private static let words = [
        "the ", "salt ", "ferry ", "Ilse", "’s ", "lamp, ", "“No,” ", "said ", "— ", "e\u{301}t\u{E9} ", "a\u{AD}b ", "\u{A0}", "  ", " ",
        "чайка ", "Ильза ", "înger ", "țară ", "שלום ", "הגשם ", "مرحبا ", "東京 ", "ひかり ", "서울 ", "Ωmega ", "🦦 ", "👩‍👩‍👧 ", "&amp; ", "<b> ", "\"q\" ",
        "]]> ", "1984 ", "3. ", "\u{200F}", "\u{2011}", "x\u{2060}y ", "\u{85}", "~", "…",
    ]
    /// Lines that mean something elsewhere and must stay ordinary text here.
    private static let traps = ["***", "* * *", "#", "---", "Chapter 7", "Prologue", "1", "Part two", " ", "_Scene1", "HYPERLINK \"x\""]
    private static let links = ["https://example.com/doors?a=1&b=2", "http://example.org/a%20b", "mailto:nobody@example.com"]
    private static let oddLinks = [
        "https://example.com/a b", "https://exämple.com/ü", "#place", "C:\\books\\one.docx", "say \"hi\"", "http://[bad", "x", "https://example.com/%zz",
        "http://a..b/", "../../etc/passwd", "back\\", "",
    ]
    private static let languages: [LanguageTag] = ["ro", "ru", "he", "ar", "ja", "ko", "zh-Hant", "en-GB", "sr-Latn", "pt-BR", "x-invented", "la"]
    private static let kinds: [BlockKind] = [
        .quote, .epigraph, .letter, .verse, .sceneHeading, .action, .cue, .dialogue, .parenthetical, .transition, .stageDirection, "recipe-step",
    ]

    mutating func make() throws -> Project {
        let form = dice.pick([FormID.novel, .novel, .storyCollection, .essays, .verse, .stagePlay, .screenplay])
        var project = Project(
            id: ids.make(), title: dice.chance(80) ? "The Salt & Ferry" : "", author: dice.chance(70) ? "A. Writer" : "",
            language: dice.pick(["en", "en", "ru", "ro", "he", "en-GB", "en-US"]), form: form
        )
        if dice.chance(50) {
            saw("front")
            try add(dice.pick([.dedication, .epigraph, .titlePage, .foreword]), in: .front, inside: nil, to: &project)
        }
        for _ in 0..<(1 + dice.roll(4)) {
            if dice.chance(30) {
                saw("parts")
                let part = try add(.part, in: .body, inside: nil, to: &project)
                for _ in 0..<dice.roll(3) { try add(dice.pick([.chapter, .story]), in: .body, inside: part, to: &project) }
            } else {
                try add(dice.pick([.chapter, .chapter, .prologue, .epilogue, .story, .essay, .poem, .act]), in: .body, inside: nil, to: &project)
            }
        }
        if dice.chance(40) {
            saw("back")
            try add(dice.pick([.acknowledgements, .notes]), in: .back, inside: nil, to: &project)
        }
        if dice.chance(20) { try add(.loose, in: .unplaced, inside: nil, to: &project) }
        return project
    }

    @discardableResult
    private mutating func add(_ role: SectionRole, in zone: OutlineZone, inside parent: SectionID?, to project: inout Project) throws -> SectionID {
        let title: ExactString = dice.chance(75) ? ExactString(text(3)) : ""
        if title.isEmpty { saw("untitled") }
        let id = try project.addSection(role: role, title: title, in: zone, inside: parent, ids: &ids)
        try project.updateSection(id) { header in
            if dice.chance(25) { header.language = dice.pick(Self.languages) }
            if dice.chance(20) { header.note = "A private note & <more>.\nOn two lines." }
        }
        var opening: [TextBlock] = [], scenes: [ProjectScene] = []
        if dice.chance(45) {
            saw("opening")
            opening = blocks(1 + dice.roll(4))
        }
        for _ in 0..<dice.roll(4) {
            saw("scenes")
            scenes.append(ProjectScene(
                id: ids.make(), title: dice.chance(30) ? ExactString(text(2)) : "", note: dice.chance(20) ? "Rain & \"wind\"." : "",
                blocks: dice.chance(10) ? [] : blocks(1 + dice.roll(5))
            ))
        }
        try project.setSection(ProjectSection(header: project.sections[id]!.header, opening: opening, scenes: scenes))
        return id
    }

    private mutating func text(_ length: Int) -> String {
        var result = ""
        for _ in 0..<(1 + dice.roll(length)) { result += dice.pick(Self.words) }
        return result
    }

    private mutating func blocks(_ count: Int) -> [TextBlock] { (0..<count).map { _ in block(depth: 0) } }

    private mutating func block(depth: Int, isCaption: Bool = false) -> TextBlock {
        var header = BlockHeader(id: ids.make())
        if !isCaption {
            if dice.chance(25) {
                saw("kinds")
                header.kind = dice.pick(Self.kinds)
            } else if dice.chance(10) {
                saw("heading")
                header.kind = .heading
                header.level = dice.pick([nil, 1, 2, 3])
            }
        }
        if dice.chance(20) { header.language = dice.pick(Self.languages) }
        if dice.chance(8) {
            saw("blank")
            return TextBlock(header: header, inlines: [])
        }
        if dice.chance(6) {
            saw("looks like a break")
            return TextBlock(header: header, inlines: [.text(ExactString(dice.pick(Self.traps)), .none)])
        }
        var inlines: [Inline] = []
        for _ in 0..<(1 + dice.roll(5)) {
            if depth < 1, dice.chance(8) {
                saw(isCaption ? "notes in captions" : "footnote")
                inlines.append(.footnote(Footnote(id: ids.make(), content: (0..<(1 + dice.roll(2))).map { _ in block(depth: 1) })))
                continue
            }
            if !isCaption, dice.chance(6) {
                saw("picture")
                inlines.append(picture(depth: depth))
                continue
            }
            var marks = Marks()
            if dice.chance(35) {
                saw("marks")
                let styles: [InlineStyle] = [.emphasis, .strong, .underline, .strikethrough, .smallCaps, dice.chance(50) ? .superscript : .subscript]
                marks.styles = Set(styles.filter { _ in dice.chance(35) })
            }
            if dice.chance(12) {
                saw("language")
                marks.language = dice.pick(Self.languages)
            }
            if dice.chance(8) {
                let isOdd = dice.chance(50)
                saw(isOdd ? "odd link" : "link")
                marks.link = ExactString(dice.pick(isOdd ? Self.oddLinks : Self.links))
            }
            var words = text(6)
            if dice.chance(10) { saw("line break"); words += "\u{2028}" + text(2) }
            if dice.chance(8) { saw("tab"); words = "\t" + words }
            if words.unicodeScalars.contains(where: { (0x590...0x6FF).contains($0.value) }) { saw("right to left") }
            inlines.append(.text(ExactString(words), marks))
        }
        return TextBlock(header: header, inlines: inlines)
    }

    private mutating func picture(depth: Int) -> Inline {
        let data = TestPicture.plain(dice.roll(6))
        let name = AssetNames.name(of: data, type: "png")
        pictures[name] = data
        var caption: [TextBlock] = []
        for _ in 0..<dice.roll(3) {
            saw("caption")
            caption.append(block(depth: depth, isCaption: true))
        }
        return .picture(Picture(
            id: ids.make(), asset: name, placement: dice.pick([.inText, .inText, .fullPage, .ornament, "margin"]),
            alternativeText: dice.chance(60) ? ExactString("A gull & \"two\"\n<boats>\t(blue)") : "", caption: caption
        ))
    }
}
