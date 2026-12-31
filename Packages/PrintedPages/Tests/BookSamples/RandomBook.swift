import Foundation
import ProjectFile
import ProjectModel
import PrintedPages

/// A project with every combination that pages and e-books have to carry, in any form. The words are nonsense.
package struct RandomBook {
    private var dice: Dice
    private var ids: IdentityMaker

    package init(seed: UInt64) { (dice, ids) = (Dice(seed), IdentityMaker(Dice(seed &+ 1_000_003))) }

    /// Wide, tall, tiny, and one whose file is gone.
    private static let pictures: [(name: AssetName, data: Data?)] = [(900, 400), (300, 2000), (20, 16), nil].enumerated().map { number, size in
        (AssetName(data: Data("\(number)".utf8), fileExtension: "png")!, size.map { Drawn.png($0.0, $0.1) })
    }
    package static let picture: PictureReader = { name in
        guard let data = pictures.first(where: { $0.name == name })?.data else { throw CocoaError(.fileNoSuchFile) }
        return data
    }
    private static let words = [
        "the ", "salt ", "ferry ", "Ilse", "’s ", "lamp, ", "“No,” ", "said ", "— ", "word—word ", "e\u{301}t\u{E9} ", "un\u{AD}usual ", "\u{A0}", "  ", " ", "remembering ",
        "чайка ", "Ильза ", "înger ", "țară ", "שלום ", "הגשם ", "مرحبا ", "東京 ", "ひかり、", "서울 ", "🦦 ", "👩‍👩‍👧 ", "<b> ", "1984 ", "\u{200F}", "x\u{2060}y ", "\u{85}",
        "https://example.com/a/very/long/address/that/no/line/of/any/page/could/ever/hold/without/breaking/it/somewhere ", "Straße ", "ŉ", "\u{1}", "\n", "\r\n", "\u{FFFC}",
    ]
    private static let kinds: [BlockKind] = [
        .paragraph, .paragraph, .paragraph, .heading, .quote, .epigraph, .letter, .verse, .sceneHeading, .action, .cue, .dialogue, .parenthetical, .transition,
        .stageDirection, "recipe-step",
    ]
    private static let languages: [LanguageTag] = ["ro", "ru", "he", "ar", "ja", "ko", "zh-Hant", "en-GB", "tr", "x-invented", "de"]
    private static let styles: [InlineStyle] = [.emphasis, .strong, .underline, .strikethrough, .smallCaps, .subscript, .superscript, "sparkling"]

    package mutating func make(_ form: FormID) throws -> Project {
        var project = Project(
            id: ids.make(), title: dice.chance(80) ? "The Salt & Ferry" : "", author: dice.chance(70) ? "A. Writer" : "",
            language: dice.pick(["en", "en", "ru", "ro", "he", "de", "ja"]), form: form
        )
        if dice.chance(50) { try add(dice.pick([.dedication, .epigraph, .titlePage, .foreword]), .front, nil, &project) }
        for _ in 0..<(1 + dice.roll(3)) {
            let part = dice.chance(30) ? try add(dice.pick([.part, .act]), .body, nil, &project) : nil
            for _ in 0..<(1 + dice.roll(2)) { try add(dice.pick([.chapter, .prologue, .story, .poem, .loose]), .body, part, &project) }
        }
        if dice.chance(40) { try add(.acknowledgements, .back, nil, &project) }
        if dice.chance(30) { try add(.loose, .unplaced, nil, &project) }
        return project
    }

    @discardableResult
    private mutating func add(_ role: SectionRole, _ zone: OutlineZone, _ parent: SectionID?, _ project: inout Project) throws -> SectionID {
        let id = try project.addSection(role: role, title: dice.chance(70) ? ExactString(text(3)) : "", in: zone, inside: parent, ids: &ids)
        try project.updateSection(id) { if dice.chance(25) { $0.language = dice.pick(Self.languages) } }
        let opening = dice.chance(45) ? blocks(1 + dice.roll(4)) : []
        let scenes = (0..<dice.roll(4)).map { _ in ProjectScene(id: ids.make(), title: dice.chance(30) ? "A scene" : "", blocks: blocks(dice.roll(6))) }
        if let header = project.sections[id]?.header { try project.setSection(ProjectSection(header: header, opening: opening, scenes: scenes)) }
        return id
    }

    private mutating func text(_ length: Int) -> String { (0..<(1 + dice.roll(length))).map { _ in dice.pick(Self.words) }.joined() }

    private mutating func blocks(_ count: Int) -> [TextBlock] { (0..<count).map { _ in block(depth: 0) } }

    private mutating func block(depth: Int) -> TextBlock {
        var header = BlockHeader(id: ids.make(), kind: dice.pick(Self.kinds))
        if header.kind == .heading { header.level = 1 + dice.roll(4) }
        if dice.chance(12) { header.language = dice.pick(Self.languages) }
        var inlines: [Inline] = []
        for _ in 0..<dice.roll(7) {
            if depth < 2, dice.chance(10) {
                inlines.append(.footnote(Footnote(id: ids.make(), content: (0..<dice.roll(4)).map { _ in block(depth: depth + 1) })))
            } else if dice.chance(5) {
                let caption = depth < 2 && dice.chance(50) ? [block(depth: depth + 1)] : []
                inlines.append(.picture(Picture(id: ids.make(), asset: dice.pick(Self.pictures).name, placement: dice.pick([.inText, .inText, .ornament, .fullPage, "sideways"]), alternativeText: "A gull", caption: caption)))
            } else {
                var marks = Marks()
                if dice.chance(35) { marks.styles = Set(Self.styles.filter { _ in dice.chance(30) }) }
                if dice.chance(12) { marks.language = dice.pick(Self.languages) }
                if dice.chance(8) { marks.link = "https://example.com/doors" }
                inlines.append(.text(ExactString(text(14)), marks))
            }
        }
        return TextBlock(header: header, inlines: inlines)
    }
}
