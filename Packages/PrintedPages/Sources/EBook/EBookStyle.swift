import Foundation
import PrintedPages
import ProjectModel

/// How an e-book looks, worked out from the design of the printed one. Lengths go with the size of the letters or the width of the page.
/// The font, that size, the edges, the room between lines and all colours belong to whoever reads.
struct EBookStyle {
    private let design: PageDesign, form: ProjectForm
    init(_ design: PageDesign, _ form: ProjectForm) { (self.design, self.form) = (design, form) }

    static func em(_ value: Double) -> String { "\(((value * 100).rounded() / 100).formatted(.number.locale(Locale(identifier: "en_US_POSIX")).grouping(.never)))em" }
    /// Room above a paragraph, in tenths of a line.
    static func name(above lines: Double) -> String { "above\(Int((lines * 10).rounded()))" }

    /// Lines of the text, for letters of another size.
    private func lines(_ count: Double, _ scale: Double = 1) -> String { Self.em(count * design.leading / design.textSize / scale) }
    /// The same part of the width as on a page, so that large letters on a small screen still have room beside them.
    private func part(_ length: Double) -> String { "\(Int((length / design.textWidth * 100).rounded()))%" }

    var sheet: String {
        let title = design.openingTitle, name = design.openingName
        var rules = [
            "p, h1, h2, h3, h4, h5, h6, blockquote, figure { margin: 0; padding: 0; text-indent: 0 }",
            "h1, h2, h3, h4, h5, h6 { font-size: 1em; font-weight: normal; -webkit-hyphens: none; hyphens: none; page-break-after: avoid; break-after: avoid }",
            "h1 { text-align: center; margin: \(lines(design.openingDrop)) 0 \(lines(design.openingGap)) }",
            ".name { display: block; margin-bottom: \(lines(name.after))\(design.isNameInSmallCapitals ? "; font-variant: small-caps; letter-spacing: 0.1em" : "") }",
            ".title { display: block; font-size: \(Self.em(title.scale)); line-height: 1.2 }",
            ".display { margin-top: \(lines(design.openingDrop)); margin-top: 25vh }",
            ".display h1 { margin-top: 0 }",
            ".centred, .author { text-align: center }",
            ".break { text-align: center; margin: \(lines(0.5)) 0 }",
            ".small { font-variant: small-caps }",
            "sup, sub { font-size: 0.75em; line-height: 0 }",
            "a[role=\"doc-noteref\"], a[role=\"doc-backlink\"] { text-decoration: none }",
            ".picture { margin: \(lines(0.5)) 0; text-align: center; page-break-inside: avoid; break-inside: avoid }",
            ".plate { page-break-before: always; break-before: page; page-break-after: always; break-after: page }",
            "img { max-width: 100%; max-height: 90vh; object-fit: contain }",
            ".caption { font-size: \(Self.em(design.noteScale)); text-align: center }",
            ".notes { margin-top: \(lines(2)); font-size: \(Self.em(design.noteScale)) }",
            ".notes aside:first-child { border-top: thin solid; padding-top: \(lines(0.5)) }",
        ]
        if form.pageLayout == .stagePlayPages { rules.append(".scene { text-align: center; margin: \(lines(1)) 0 \(lines(0.5)) }") }
        let kinds = [(BlockKind.paragraph, PageDesign.plain)] + design.looks.sorted { $0.key.name.string < $1.key.name.string }.map { ($0.key, $0.value) } + [(ParagraphRules.source, design.source)]
        for (kind, look) in kinds { rules += self.rules(kind, look) }
        return rules.joined(separator: "\n") + "\n"
    }

    private func rules(_ kind: BlockKind, _ look: PageDesign.Look) -> [String] {
        let own = ".\(kind.name.string)", scale = look.scale
        var says: [String] = [], turned: [String] = []
        let start = look.insets.start + look.turnover, end = look.insets.end
        if start > 0 || end > 0 {
            says += ["margin-left: \(part(start))", "margin-right: \(part(end))"]
            if start != end { turned += ["margin-left: \(part(end))", "margin-right: \(part(start))"] }
        }
        if look.turnover > 0 { says.append("text-indent: \(part(-look.turnover))") }
        if scale != 1 { says.append("font-size: \(Self.em(scale))") }
        if look.isBold { says.append("font-weight: bold") }
        if look.isItalic { says.append("font-style: italic") }
        switch look.edge {
        case .centred?: says.append("text-align: center")
        case .ragged?: (says, turned) = (says + ["text-align: left"], turned + ["text-align: right"])
        case .opposite?: (says, turned) = (says + ["text-align: right"], turned + ["text-align: left"])
        case .even?, nil: break
        }
        if look.staysWithNext { says += ["page-break-after: avoid", "break-after: avoid"] }
        var result = says.isEmpty ? [] : ["\(own) { \(says.joined(separator: "; ")) }"]
        if !turned.isEmpty { result.append("\(own)[dir=\"rtl\"] { \(turned.joined(separator: "; ")) }") }
        // Italics within italics stand upright, as in any book.
        if look.isBold { result.append("\(own) strong { font-weight: normal }") }
        if look.isItalic { result.append("\(own) em { font-style: normal }") }
        if !look.isPlain, case .indented(let width, _) = design.paragraphs { result.append("\(own).in { text-indent: \(Self.em(width / design.textSize / scale)) }") }
        for room in Set(([look] + design.looks.values).flatMap { [$0.before, $0.after] }).sorted() where room > 0 {
            result.append("\(own).\(Self.name(above: room)) { margin-top: \(lines(room, scale)) }")
        }
        let lower = design.look(kind, level: 2)
        if lower.scale != scale { result.append("\(own).lower { font-size: \(Self.em(lower.scale)) }") }
        // No larger than the rest of a footnote.
        if scale > 1 { result.append(".notes \(own), .notes \(own).lower { font-size: 1em }") }
        return result
    }
}
