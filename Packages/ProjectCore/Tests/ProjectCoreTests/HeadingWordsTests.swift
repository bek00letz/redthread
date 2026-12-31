import Testing
@testable import ProjectModel

@Suite("Titles that say which chapter they are")
struct HeadingWordsTests {
    private func isSaid(_ title: String, _ role: SectionRole = .chapter, _ language: LanguageTag = "en") -> Bool {
        HeadingWords.isSaid(in: title, as: role, language: language)
    }

    @Test("a chapter word and a number, or only a number", arguments: [
        "Chapter 1", "Chapter 1: The lamp", "Chapter 12 The lamp", "CHAPTER ONE", "Chapter One", "chapter twenty-one: Salt", "Chapter Twenty One Salt",
        "Chapter IV", "Chapter iv. Salt", "Chapter 3—The lamp", "Chapter #3", "Part Two: The ledger", "Book One", "Chapter One Hundred",
        "1", "7.", "IV", "iv", "Seven", "Twenty-one", "TEN", "Capitolul 3", "Kapitel 4: Salz", "1. Kapitel", "Глава 1", "第三章", "第十二章 灯", "제1장",
    ])
    func says(_ title: String) { #expect(isSaid(title)) }

    @Test("a title that only has a number in it", arguments: [
        "Seven bells", "1984 was cold", "The lamp", "", " ", "—", "Chapter", "Chapter and verse", "Chapter house", "Part of him", "Parting",
        "1. The lamp", "The first chapter", "One part salt", "Mix", "Liv", "Vi", "MIX", "I’m here", "Four and twenty", "Prologue", "Two chapters", "2. Book of hours",
    ])
    func doesNotSay(_ title: String) { #expect(!isSaid(title)) }

    @Test("numbers in words are read in the language of the text")
    func languages() {
        for (title, language) in [("Capitolul Douăzeci și unu", "ro"), ("Treisprezece", "ro"), ("Kapitel Einundzwanzig", "de"), ("Dreizehn", "de"),
                                  ("Chapitre vingt-deux : Le sel", "fr"), ("Capítulo doce", "es"), ("Глава двенадцать", "ru")] {
            #expect(isSaid(title, .chapter, LanguageTag(name: ExactString(language))), "\(title)")
        }
        #expect(!isSaid("Dreizehn"))
        #expect(isSaid("Seven", .chapter, "ro"))
    }

    @Test("a part that is named and not counted")
    func named() {
        #expect(isSaid("Prologue", .prologue) && isSaid("Prologue: The boat", .prologue) && isSaid("Epilog", .epilogue, "de"))
        #expect(!isSaid("The boat", .prologue) && !isSaid("Notes from the harbour", .notes) && !isSaid("Epilogue", .prologue))
        #expect(isSaid("Act 2", .act) && isSaid("Story Three: Salt", .story) && !isSaid("Act of faith", .act))
    }

    @Test("a line in running text is not taken for a heading")
    func setApart() {
        #expect(HeadingWords.numbered("Part one of the plan was simple.")?.isSetApart == false)
        #expect(HeadingWords.numbered("Part One: Salt")?.isSetApart == true && HeadingWords.numbered("Part one-way")?.isSetApart == false)
        #expect(HeadingWords.numbered("Chapter 3 Salt")?.isInFigures == true)
    }

    @Test("The line above a title is what a book says there, and never in a language the book isn't in")
    func lineAboveTitle() {
        func line(_ role: SectionRole, _ title: String, _ number: Int? = nil, _ language: LanguageTag = "en-GB") -> String? {
            role.lineAboveTitle(title, number: number, language: language)
        }
        #expect(line(.chapter, "Seven bells", 3) == "Chapter 3" && line(.part, "", 2) == "Part 2" && line(.act, "Low water", 1) == "Act 1")
        #expect(line(.chapter, "Șapte clopote", 3, "ro") == "3" && line(.chapter, "", 3, "ja") == "3")
        #expect(line(.chapter, "Chapter 7", 3) == nil && line(.chapter, "Capitolul 7", 3, "ro") == nil && line(.chapter, "IV", 3) == nil)
        #expect(line(.prologue, "The bell") == "Prologue" && line(.prologue, "Prologue") == nil && line(.prologue, "Clopotul", nil, "ro") == nil)
        // A collection doesn't count its stories and poems, and nobody writes "Dedication" above one.
        for role in [SectionRole.story, .poem, .essay, .dedication, .epigraph, .titlePage, .loose] { #expect(line(role, "Salt", 2) == nil) }
    }
}
