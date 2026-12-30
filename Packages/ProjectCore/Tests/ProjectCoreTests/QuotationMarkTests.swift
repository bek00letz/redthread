import ProjectModel
import Testing

@Suite("Quotation marks")
struct QuotationMarkTests {
    /// Paragraphs with their marks, as a reader sees them. "#" stands for a footnote.
    private func shown(_ texts: [String], _ language: LanguageTag = "en", own: LanguageTag? = nil) -> [String] {
        var ids = IdentityMaker.repeatable(5)
        let blocks = texts.map { text in
            var inlines: [Inline] = []
            for (index, piece) in text.split(separator: "#", omittingEmptySubsequences: false).enumerated() {
                if index > 0 { inlines.append(.footnote(Footnote(id: ids.make(), content: []))) }
                inlines.append(.text(ExactString(String(piece)), .none))
            }
            return TextBlock(header: BlockHeader(id: ids.make(), kind: .quote, language: own), inlines: inlines)
        }
        return zip(blocks, QuotationMarks.around(blocks, in: language)).map { block, marks in
            guard let marks else { return block.plainText.replacing("\u{FFFC}", with: "#") }
            let units = Array(block.plainText.utf16)
            let head = String(decoding: units[..<marks.end], as: UTF16.self), tail = String(decoding: units[marks.end...], as: UTF16.self)
            return ((marks.before ?? "") + head + (marks.after ?? "") + tail).replacing("\u{FFFC}", with: "#")
        }
    }

    @Test("follow the language of the text", arguments: [
        ("en", "“Low water.”"), ("ro", "„Low water.”"), ("de", "„Low water.“"), ("ru", "«Low water.»"),
        ("fr", "«\u{A0}Low water.\u{A0}»"), ("fr-CH", "«Low water.»"), ("ja", "「Low water.」"), ("sv", "”Low water.”"),
        ("not a language", "“Low water.”"),
    ] as [(LanguageTag, String)])
    func languages(_ language: LanguageTag, _ expected: String) {
        #expect(shown(["Low water."], language) == [expected])
        // Said of the quote itself, it counts more than what is around it.
        #expect(shown(["Low water."], "en", own: language) == [expected])
    }

    @Test("over several paragraphs follow that language's rule")
    func severalParagraphs() {
        let texts = ["One.", "Two.", "Three."]
        #expect(shown(texts) == ["“One.", "“Two.", "“Three.”"])
        #expect(shown(texts, "fr") == ["«\u{A0}One.", "«\u{A0}Two.", "«\u{A0}Three.\u{A0}»"])
        #expect(shown(texts, "ru") == ["«One.", "Two.", "Three.»"])
        #expect(shown(texts, "es") == ["“One.", "”Two.", "”Three.”"])
    }

    @Test("are never doubled", arguments: [
        // The author's own, whole, half and in another style.
        (["“One.”"], ["“One.”"]), (["\"One.\""], ["\"One.\""]), (["«One.»"], ["«One.»"]), (["‘Don’t.’"], ["‘Don’t.’"]),
        (["“One."], ["“One.”"]), (["One.”"], ["“One.”"]), (["“"], ["“”"]),
        (["“One.", "Two.”"], ["“One.", "Two.”"]), (["“One.", "“Two.”"], ["“One.", "“Two.”"]),
        (["“One.”", "“Two.”"], ["“One.”", "“Two.”"]), (["“One.", "Two."], ["“One.", "“Two.”"]),
        // Speech inside the quote is not a mark around it.
        (["She said “no” twice."], ["“She said “no” twice.”"]), (["“No,” she said."], ["‘“No,” she said.’"]),
        (["She said “no”"], ["‘She said “no”’"]), (["“A” and “B”"], ["‘“A” and “B”’"]),
        // Apostrophes are not marks.
        (["’Twas low."], ["“’Twas low.”"]), (["The dogs’"], ["“The dogs’”"]),
    ])
    func typedMarks(_ texts: [String], _ expected: [String]) { #expect(shown(texts) == expected) }

    @Test("stand at the words, not at spaces, footnotes or empty lines")
    func edges() {
        #expect(shown([""]) == [""])
        #expect(shown(["", " "]) == ["", " "])
        #expect(shown(["#"]) == ["#"])
        #expect(shown(["One.#"]) == ["“One.”#"])
        #expect(shown(["One. ##"]) == ["“One.” ##"])
        #expect(shown(["One.#”"]) == ["“One.#”"])
        #expect(shown(["One#two. "]) == ["“One#two.” "])
        #expect(shown(["One.", "", "Two.", ""]) == ["“One.", "", "“Two.”", ""])
    }

    @Test("are for quotes only, and end where the quote does")
    func neighbours() {
        var ids = IdentityMaker.repeatable(6)
        let blocks = [BlockKind.quote, .paragraph, .quote, .quote, .letter].map { TextBlock(id: ids.make(), kind: $0, text: "Word.") }
        let marks = QuotationMarks.around(blocks, in: "en")
        #expect(marks.map { $0?.before } == ["“", nil, "“", "“", nil])
        #expect(marks.map { $0?.after } == ["”", nil, nil, "”", nil])
        // They are not words, and nothing that searches the text finds them.
        #expect(blocks.map(\.plainText) == Array(repeating: "Word.", count: 5))
    }

    @Test("words marked as another language bring its marks if that is all there is")
    func markedWords() {
        var ids = IdentityMaker.repeatable(7)
        let french = Marks(language: "fr")
        func quote(_ inlines: [Inline]) -> [QuotationMarks?] {
            QuotationMarks.around([TextBlock(header: BlockHeader(id: ids.make(), kind: .quote), inlines: inlines)], in: "en")
        }
        #expect(quote([.text("Bonne nuit.", french)])[0]?.before == "«\u{A0}")
        #expect(quote([.text("He said ", .none), .text("bonne nuit.", french)])[0]?.before == "“")
    }
}
