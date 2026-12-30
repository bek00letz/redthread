import Foundation
import ProjectModel
import Testing
@testable import WordFiles

@Suite("Chapters and scenes")
struct StructureTests {
    private static let long = String(repeating: "The tide went out and did not come back that day. ", count: 60)

    private func shape(_ result: WordImport) -> [String] {
        func names(_ nodes: [OutlineNode], _ depth: Int) -> [String] {
            nodes.flatMap { node -> [String] in
                let section = result.project.sections[node.section]!
                return ["\(String(repeating: "-", count: depth))\(section.header.role) “\(section.title)” \(section.scenes.count)"] + names(node.children, depth + 1)
            }
        }
        return OutlineZone.allCases.flatMap { zone in names(result.project.outline[zone], 0).map { "\(zone.rawValue) \($0)" } }
    }

    @Test("headings, ornaments, blank lines, and front and back matter")
    func usual() throws {
        let result = try HandMadeFile(
            p("The Salt Ferry", style: "Title") + p("For whoever kept the lamp lit.", "<w:pageBreakBefore/>")
                + p("Prologue", style: "Heading1") + p("Fog.")
                + p("The crossing", style: "Heading1") + p("") + p("One.") + p("* * *") + p("Two.") + p("⁂") + p("Three.") + p("")
                + p("The ledger", style: "Heading1") + p("Four.") + p("") + p("Five.") + p("Acknowledgements", style: "Heading1") + p("Thanks.")
        ).imported()
        #expect(shape(result) == [
            "front title-page “” 0", "front dedication “” 0", "body prologue “Prologue” 1", "body chapter “The crossing” 3",
            "body chapter “The ledger” 1", "back acknowledgements “Acknowledgements” 0",
        ])
        #expect(result.project.title == "The Salt Ferry")
        // Ornaments are the breaks here, so the blank line inside a chapter stays as it is.
        #expect(result.project.sceneTexts.last == ["Four.", "", "Five."])
        #expect(result.report.count(.blankLines) == 2)
        #expect(result.report.count(.sceneBreaks) == 2)
    }

    @Test("parts with chapters in them")
    func parts() throws {
        let result = try HandMadeFile(
            p("Low water", style: "Heading1") + p("One", style: "Heading2") + p("a") + p("Two", style: "Heading2") + p("b")
                + p("High water", style: "Heading1") + p("Three", style: "Heading2") + p("c") + p("Four", style: "Heading2") + p("d")
                + p("Epilogue", style: "Heading1") + p("e")
        ).imported()
        #expect(shape(result) == [
            "body part “Low water” 0", "body -chapter “One” 1", "body -chapter “Two” 1", "body part “High water” 0",
            "body -chapter “Three” 1", "body -chapter “Four” 1", "body epilogue “Epilogue” 1",
        ])
    }

    @Test("a chapter with subheadings is not a part, and a lone first heading is the name of the book")
    func subheadings() throws {
        let sub = try HandMadeFile(
            p("Doors", style: "Heading1") + p("Text first.") + p("More.") + p("Hinges", style: "Heading2") + p("a")
                + p("Windows", style: "Heading1") + p("Text first.") + p("More.") + p("Glass", style: "Heading2") + p("b")
        ).imported()
        #expect(shape(sub) == ["body chapter “Doors” 1", "body chapter “Windows” 1"])
        let heading = try #require(sub.project.inOrder.first?.blocks.first { $0.kind == .heading })
        #expect(heading.plainText == "Hinges" && heading.header.level == 1)

        let named = try HandMadeFile(
            p("The Salt Ferry", style: "Heading1") + p("One", style: "Heading2") + p("a") + p("Two", style: "Heading2") + p("b")
        ).imported()
        #expect(shape(named) == ["front title-page “The Salt Ferry” 0", "body chapter “One” 1", "body chapter “Two” 1"])
        #expect(named.project.title == "The Salt Ferry")
    }

    @Test("headings are found by what they are, in any language")
    func otherLanguages() throws {
        func style(_ id: String, _ name: String, _ more: String = "") -> String {
            "<w:style w:type=\"paragraph\" w:styleId=\"\(id)\"><w:name w:val=\"\(name)\"/>\(more)</w:style>"
        }
        for (id, styles) in [
            // Word translates the identifier and keeps the name in English.
            ("berschrift1", style("berschrift1", "heading 1")), ("Ttulo1", style("Ttulo1", "heading 1")), ("1", style("1", "heading 1")),
            // Other programs translate the name, but say how high in the outline it is.
            ("a5", style("a5", "Заголовок первого уровня", "<w:pPr><w:outlineLvl w:val=\"0\"/></w:pPr>")),
            // A style of the author's own, based on a heading.
            ("Mine", style("Base", "heading 1") + style("Mine", "Kapitelanfang", "<w:basedOn w:val=\"Base\"/>")),
            // Only a translated name.
            ("Titlu1", style("Titlu1", "Titlu 1")), ("x", style("x", "見出し 1")),
            // Never described at all.
            ("Heading1", ""),
        ] {
            var file = HandMadeFile(p("Eins", style: id) + p("a") + p("Zwei", style: id) + p("b"))
            file.styles = styles
            let result = try file.imported()
            #expect(shape(result) == ["body chapter “Eins” 1", "body chapter “Zwei” 1"], "\(id)")
        }
        // Based on a heading, but said not to be one.
        var file = HandMadeFile(p("Not a heading", style: "Off") + p("a"))
        file.styles = style("Base", "heading 1") + style("Off", "Off", "<w:basedOn w:val=\"Base\"/><w:pPr><w:outlineLvl w:val=\"9\"/></w:pPr>")
        #expect(try file.imported().project.titles == [""])
    }

    @Test("without styles, words such as Chapter 4 are enough, in several languages")
    func wording() throws {
        for (first, second) in [("Chapter One", "Chapter Two: The Ledger"), ("Chapter Twenty-One", "Chapter Twenty-Two. Salt"), ("Глава 1", "Глава 2"), ("Capitolul I", "Capitolul II"), ("第一章", "第二章 灯"), ("1", "2")] {
            let result = try HandMadeFile(p(first) + p("Part of him wanted to stay.") + p(second) + p("He left.")).imported()
            #expect(shape(result) == ["body chapter “\(first)” 1", "body chapter “\(second)” 1"], "\(first)")
        }
        for line in ["Part of him wanted to stay.", "Chapter and verse, she said, was all he knew.", "Note the time.", "Part of him: the rest had gone.", "...", "—"] {
            #expect(Wording.role(of: line) == nil && !Ornament.isOne(line), "\(line)")
        }
        for sign in ["***", "* * *", "#", "⁂", "~", "---", "•", "* - *", "❦"] { #expect(Ornament.isOne(sign), "\(sign)") }
    }

    @Test("without headings, new pages begin chapters")
    func pages() throws {
        let result = try HandMadeFile(
            p(Self.long) + "<w:p>" + r("The end of it.") + "<w:r><w:br w:type=\"page\"/></w:r></w:p>" + p(Self.long)
                + "<w:p><w:pPr><w:sectPr><w:type w:val=\"nextPage\"/></w:sectPr></w:pPr></w:p>" + p(Self.long)
        ).imported()
        #expect(shape(result) == ["body chapter “” 1", "body chapter “” 1", "body chapter “” 1"])
        #expect(result.project.sceneTexts[0] == [Self.long, "The end of it."])
    }

    @Test("blank lines: scene breaks when rare, space when everywhere, and the author decides")
    func blankLines() throws {
        let rare = try HandMadeFile(p("a") + p("b") + p("c") + p("d") + p("") + p("e") + p("f") + p("g") + p("h") + p("i")).read()
        var structure = rare.structure()
        #expect(structure.asksAboutBlankLines && structure.blankLines == .sceneBreaks && structure.sceneBreakCount == 1)
        #expect(structure.places.first { $0.choice == .scene }?.reasons == [.blankLine])
        var ids = IdentityMaker.repeatable(1)
        #expect(try rare.makeProject(structure, ids: &ids).project.sceneTexts == [["a", "b", "c", "d"], ["e", "f", "g", "h", "i"]])
        structure.treatBlankLines(as: .keep)
        #expect(try rare.makeProject(structure, ids: &ids).project.sceneTexts == [["a", "b", "c", "d", "", "e", "f", "g", "h", "i"]])

        let everywhere = try HandMadeFile(["a", "", "b", "", "c", "", "", "", "d", "", "e", "", "f"].map { p($0) }.joined()).read()
        structure = everywhere.structure()
        #expect(structure.blankLines == .spacing)
        let result = try everywhere.makeProject(structure, ids: &ids)
        #expect(result.project.sceneTexts == [["a", "b", "c"], ["d", "e", "f"]])
        #expect(result.report.count(.blankLines) == 6)
    }

    @Test("the author can change any of it before a project is made")
    func corrections() throws {
        let manuscript = try HandMadeFile(p("One", style: "Heading1") + p("a") + p("***") + p("b") + p("c") + p("Two", style: "Heading1") + p("d")).read()
        var structure = manuscript.structure()
        #expect(structure.places.map(\.paragraph) == [0, 2, 5])
        #expect(structure.places[0].reasons == [.heading(style: "heading 1", level: 1)])
        #expect(structure.places[1].reasons.first?.sentence == "A line with only “***”")
        structure.set(.text, at: 2)
        structure.set(.scene, at: 4)
        structure.set(.text, at: 5)
        var ids = IdentityMaker.repeatable(1)
        let result = try manuscript.makeProject(structure, ids: &ids)
        #expect(shape(result) == ["body chapter “One” 2"])
        #expect(result.project.sceneTexts == [["a", "***", "b"], ["c", "Two", "d"]])
        // A line of the report can lead to its paragraph.
        #expect(result.project.sections.values.flatMap(\.blocks).first { $0.id == result.blocks[4] }?.plainText == "c")
    }

    @Test("a picture or a note in a title is kept below it")
    func titlesWithMore() throws {
        var file = HandMadeFile(
            "<w:p><w:pPr><w:pStyle w:val=\"Heading1\"/></w:pPr>" + r("The ") + r("Marrow", "<w:i/>") + "<w:r><w:footnoteReference w:id=\"2\"/></w:r></w:p>" + p("a")
        )
        file.notes = "<w:footnote w:id=\"2\">" + p("A boat.") + "</w:footnote>"
        let result = try file.imported()
        #expect(result.project.titles == ["The Marrow"])
        #expect(result.project.allWords.contains("A boat."))
        #expect(result.report.count(.titleElements) == 1 && result.report.count(.titleFormatting) == 1)
    }

    @Test("other forms name their pieces their own way")
    func forms() throws {
        let file = HandMadeFile(p("Hail", style: "Heading1") + p("a") + p("Fog", style: "Heading1") + p("b"))
        let stories = try file.imported(form: .storyCollection)
        #expect(shape(stories) == ["body story “Hail” 1", "body story “Fog” 1"])
        // Every story has a world of its own.
        #expect(Set(stories.project.sections.keys.map { stories.project.world(of: $0) }).count == 2)
        #expect(shape(try file.imported(form: .essays)) == ["body essay “Hail” 0", "body essay “Fog” 0"])
    }

    @Test("an empty document becomes a project with one place to write")
    func empty() throws {
        for body in ["", p(""), p("***")] {
            let result = try HandMadeFile(body).imported()
            #expect(result.project.sections.count == 1)
        }
    }
}
