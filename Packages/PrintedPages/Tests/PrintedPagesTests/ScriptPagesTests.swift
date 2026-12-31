import BookSamples
import Foundation
import ProjectModel
import Testing
@testable import PrintedPages

/// The pages of a screenplay and of a play.
@MainActor @Suite struct ScriptPagesTests {
    private static let forms: [(FormID, (PageDesign.Size) -> PageDesign)] = [(.screenplay, PageDesign.screenplay), (.stagePlay, PageDesign.stagePlay)]

    private func script(_ form: FormID, _ scenes: [[(BlockKind, String)]]) throws -> Project {
        var book = Book("", author: "", form: form)
        let made = scenes.map { $0.map { book.block($1, $0) } }
        try book.add("", ProjectForm.named(form).bodyRoles[0], made)
        return book.project
    }

    /// Speeches of any length, with asides, directions and new scenes.
    private func long(_ form: FormID, seed: UInt64, lines: Int = 120) throws -> Project {
        var dice = Dice(seed), scenes: [[(BlockKind, String)]] = []
        let telling = ProjectForm.named(form).telling, names = ["Ansgar", "Ilse", "Old woman (V.O.)", "Marek"]
        func say(_ sentences: Int) -> String { (0..<sentences).map { _ in Filler.sentence(&dice, 2 + dice.roll(14)) }.joined(separator: " ") }
        for number in 0..<lines {
            if number.isMultiple(of: 25) { scenes.append([(.sceneHeading, "int. harbour \(number) - night"), (telling, say(3))]) }
            var made: [(BlockKind, String)] = [(.cue, dice.pick(names))]
            if dice.chance(20) { made.append((.parenthetical, "quietly")) }
            made.append((.dialogue, say(1 + dice.roll(dice.chance(10) ? 40 : 8))))
            if dice.chance(20) { made += [(.parenthetical, "to the bell"), (.dialogue, say(1 + dice.roll(5)))] }
            if dice.chance(25) { made.append((telling, say(1 + dice.roll(5)))) }
            scenes[scenes.count - 1] += made
        }
        return try script(form, scenes)
    }

    private func column(_ line: SetLine) -> Int { Int((line.x / 7.2).rounded()) }

    @Test func aScreenplayStandsWherePeopleLookForIt() throws {
        let project = try script(.screenplay, [
            [(.sceneHeading, "int. harbour office - night"), (.action, "Rain."), (.action, "Ansgar counts."), (.cue, "Ansgar"), (.parenthetical, "to the lamp"),
             (.dialogue, "Forty."), (.parenthetical, "louder"), (.dialogue, "One."), (.transition, "cut to:")],
            [(.sceneHeading, "ext. harbour - day"), (.cue, "Ilse"), (.dialogue, "No.")],
        ])
        let book = try PrintedPages(project, design: .screenplay(.a4)), page = book.first
        try #require(book.font.hasPrefix("Courier "))
        #expect(page.lines.map { "\(column($0)) \(Int((($0.y - 72) / 12).rounded(.up))) \(book.texts[$0.text].words($0.range))" } == [
            "0 1 INT. HARBOUR OFFICE - NIGHT", "0 3 Rain.", "0 5 Ansgar counts.", "22 7 ANSGAR", "16 8 (to the lamp)", "10 9 Forty.", "16 10 (louder)", "10 11 One.",
            "53 13 CUT TO:", "0 15 EXT. HARBOUR - DAY", "22 17 ILSE", "10 18 No.",
        ])
        // The project still says what was typed, and a click on the page finds it.
        let cue = project.sections.values.first!.blocks[3]
        #expect(cue.plainText == "Ansgar" && book.page(of: BookPlace(section: page.section!, block: cue.id, range: 2..<3)) == 0)
        #expect(book.report.lines.isEmpty && page.number == nil)
    }

    /// In the letters of the book and between its edges, with names and asides as in any script. A heading begins nothing there.
    @Test func aPageOfScriptInANovelIsAPageOfTheNovel() throws {
        var book = Book("", author: "")
        try book.add("Two reels", .chapter, [[
            book.block("She wrote it down.", .paragraph), book.block("int. kitchen - night", .sceneHeading), book.block("Rain.", .action), book.block("Jonas", .cue),
            book.block("gently", .parenthetical), book.block("I did.", .dialogue), book.block("She read it twice.", .paragraph),
        ]])
        for (design, step, indent) in [(PageDesign.book(.a5), 20.0, 15.0), (.manuscript(.a4), 36, 36)] {
            let pages = try PrintedPages(book.project, design: design), page = try #require(pages.pages.last)
            let lines = page.lines.suffix(7), left = try #require(lines.dropFirst().first).x
            #expect(lines.map { pages.texts[$0.text].words($0.range) } == ["She wrote it down.", "INT. KITCHEN - NIGHT", "Rain.", "JONAS", "(gently)", "I did.", "She read it twice."])
            #expect(lines.dropFirst().map { (($0.x - left) * 10).rounded() / 10 } == [0, 0, step * 4, step * 3, step * 2, indent])
            #expect(pages.pages.count == 1 || pages.pages.count == 2 && design.size == PageDesign.manuscript(.a4).size, "\(pages.pages.count)")
            #expect(pages.report.lines.isEmpty)
        }
    }

    @Test func aPlayNumbersItsActsAndScenes() throws {
        var book = Book("The salt road", author: "A. Writer", form: .stagePlay)
        for _ in 0..<2 {
            let scenes = (0..<2).map { _ in [book.block("A kitchen by the sea.", .sceneHeading), book.block("Ansgar", .cue), book.block("quietly", .parenthetical), book.block("Stand.", .dialogue)] }
            try book.add("", .act, scenes)
        }
        try book.add("", .act, [[book.block("Scene 1. The pier", .sceneHeading)], [book.block("The end of it.", .sceneHeading)]])
        try book.add("", .act, [[book.block("The road.", .sceneHeading)]])
        let pages = try PrintedPages(book.project, design: .stagePlay(.letter))
        let said = pages.pages.map { pages.lines($0) }
        #expect(said.first == ["The salt road", "A. Writer"])
        #expect(said[1] == ["Act 1", "Scene 1", "A kitchen by the sea.", "ANSGAR", "(quietly)", "Stand.", "Scene 2", "A kitchen by the sea.", "ANSGAR", "(quietly)", "Stand."])
        #expect(said[2].first == "Act 2" && said[3] == ["Act 3", "Scene 1. The pier", "Scene 2", "The end of it."] && said[4] == ["Act 4", "The road."])
        #expect(pages.pages.map(\.number) == [nil, 1, 2, 3, 4])
        // In a language the app has no words for, there are only numbers.
        book.project.language = "de"
        let german = try PrintedPages(book.project, design: .stagePlay(.a4))
        #expect(german.lines(german.pages[1]).prefix(2) == ["1", "1"])
    }

    /// The paper is the only difference, so everybody talks about the same page.
    @Test(arguments: [0, 1]) func everyPaperHasTheSameLines(_ form: Int) throws {
        let (id, design) = Self.forms[form], project = try long(id, seed: 3)
        let european = try PrintedPages(project, design: design(.a4)), american = try PrintedPages(project, design: design(.letter))
        #expect(european.pages.count > 10 && european.pages.count == american.pages.count)
        for (one, other) in zip(european.pages, american.pages) {
            #expect(one.lines == other.lines && one.number == other.number)
            for line in one.lines { #expect(line.y >= 72 && line.y <= 720 && european.edges(line).end <= 432.5) }
        }
    }

    @Test(arguments: [0, 1]) func aSpeechGoesOnOverThePage(_ form: Int) throws {
        let (id, design) = Self.forms[form], rules = ProjectForm.named(id)
        var parted = 0
        for seed in 0..<6 {
            let project = try long(id, seed: UInt64(seed)), book = try PrintedPages(project, design: design(.a4))
            let blocks = Dictionary(uniqueKeysWithValues: project.sections.values.flatMap(\.blocks).map { ($0.id, $0) })
            func kind(_ line: SetLine) -> BlockKind? { book.texts[line.text].block.flatMap { blocks[$0]?.kind } }
            var said: [BlockID: String] = [:]
            for (index, page) in book.pages.enumerated() {
                let words = book.lines(page), first = try #require(page.lines.first), last = try #require(page.lines.last)
                #expect(![.cue, .parenthetical, .sceneHeading].contains(kind(last)), "seed \(seed), page \(index): \(words.suffix(3))")
                for line in page.lines { if let block = book.texts[line.text].block { said[block, default: ""] += " " + book.texts[line.text].words(line.range) } }
                let isParted = words.last == "(MORE)"
                if index + 1 < book.pages.count, isParted {
                    parted += 1
                    let next = book.pages[index + 1], above = page.lines[page.lines.count - 2], below = next.lines[1]
                    let isShown = book.lines(next)[0].hasSuffix(" (CONT’D)"), ending = words[words.count - 2].last
                    #expect(isShown && kind(above) == .dialogue && ending == ".", "seed \(seed), page \(index): \(words.suffix(3))")
                    // Two lines at least on either side, or the end of all that somebody says there.
                    #expect([.dialogue, .parenthetical].contains(kind(below)))
                    if above.text == below.text {
                        #expect(next.lines.prefix { $0.text == below.text || $0 == next.lines[0] }.count >= 3 || kind(next.lines[2]) == .parenthetical)
                    }
                    #expect(book.texts[next.lines[0].text].letters.hasPrefix(name(before: above, in: book, blocks, project)), "\(book.lines(next)[0])")
                }
                if index > 0, !book.lines(book.pages[index - 1]).last!.hasPrefix("(MORE") { #expect(kind(first) != .dialogue && kind(first) != .parenthetical, "seed \(seed), page \(index)") }
                #expect(words.dropLast().allSatisfy { $0 != "(MORE)" } && words.dropFirst().allSatisfy { !$0.contains("CONT’D") })
            }
            // Not a word is lost or said twice.
            for block in blocks.values where rules.shown(block.kind) == .asTyped {
                #expect(said[block.id]?.split(separator: " ") == block.plainText.split(separator: " "), "seed \(seed)")
            }
        }
        #expect(parted > 10)
    }

    /// The whole script read from its pages, one after the other, as somebody at a table reads it.
    @Test(arguments: [0, 1]) func everyWordIsOnThePagesInItsOrder(_ form: Int) throws {
        let (id, design) = Self.forms[form], rules = ProjectForm.named(id)
        var parted = 0
        for seed in 20..<32 {
            let project = try long(id, seed: UInt64(seed), lines: 60)
            for size in [PageDesign.Size.a4, .letter] {
                let book = try PrintedPages(project, design: design(size)), section = try #require(project.outline.all.first.flatMap { project.sections[$0] })
                var read: [String] = []
                for (index, page) in book.pages.enumerated() {
                    var lines = page.lines.map { (block: book.texts[$0.text].block, words: book.texts[$0.text].words($0.range)) }
                    if index > 0, book.lines(book.pages[index - 1]).last == "(MORE)" {
                        #expect(lines.removeFirst().words.hasSuffix(" (CONT’D)"))
                        parted += 1
                    }
                    if lines.last?.words == "(MORE)" { lines.removeLast() }
                    // What is left without a paragraph is the name of an act or a scene.
                    for line in lines where line.block == nil { #expect(id == .stagePlay && (line.words == "Act 1" || line.words.hasPrefix("Scene ")), "seed \(seed): \(line.words)") }
                    read += lines.filter { $0.block != nil }.flatMap { $0.words.split(whereSeparator: \.isWhitespace).map(String.init) }
                }
                let written = section.blocks.flatMap { block in
                    let words = rules.shown(block.kind) == .inCapitals ? block.plainText.uppercased() : block.kind == .parenthetical ? "(\(block.plainText))" : block.plainText
                    return words.split(whereSeparator: \.isWhitespace).map(String.init)
                }
                #expect(read == written, "seed \(seed)")
            }
        }
        #expect(parted > 8)
    }

    private func name(before line: SetLine, in book: PrintedPages, _ blocks: [BlockID: TextBlock], _ project: Project) -> String {
        let all = project.sections.values.flatMap(\.blocks), index = all.firstIndex { $0.id == book.texts[line.text].block } ?? 0
        return all[..<index].last { $0.kind == .cue }.map { $0.plainText.uppercased() } ?? "?"
    }

    @Test func aSpeechLongerThanAPageGoesOnAndOn() throws {
        var dice = Dice(4)
        let sentences = (0..<260).map { _ in Filler.sentence(&dice, 6) }.joined(separator: " "), words = String(repeating: "salt and rope and ", count: 700)
        for text in [sentences, words] {
            let book = try PrintedPages(try script(.screenplay, [[(.sceneHeading, "int. x"), (.cue, "Ilse (cont'd)"), (.dialogue, text)]]), design: .screenplay(.letter))
            #expect(book.pages.count > 3)
            for page in book.pages.dropLast() { #expect(book.lines(page).last == "(MORE)" && page.lines.count >= 45) }
            // What the author typed isn't said a second time.
            for page in book.pages.dropFirst() { #expect(book.lines(page).first == "ILSE (CONT'D)") }
            #expect(book.pages.flatMap { $0.lines }.filter { book.texts[$0.text].block != nil }.count > 150)
        }
    }

    /// "CUT TO:" ends a scene, so it is never the first thing on a page.
    @Test func aTransitionStaysWithItsScene() throws {
        for count in 20..<30 {
            let book = try PrintedPages(try script(.screenplay, [(0..<count).map { (.action, "Line \($0).") } + [(.transition, "cut to:")], [(.sceneHeading, "int. x")]]), design: .screenplay(.a4))
            for page in book.pages { #expect(book.lines(page).first?.hasPrefix("CUT") == false, "\(count)") }
        }
    }

    /// The app has no words of its own there yet.
    @Test func inOtherLanguagesTheNameAloneGoesOn() throws {
        var dice = Dice(4)
        var project = try script(.screenplay, [[(.cue, "Ilse"), (.dialogue, (0..<200).map { _ in Filler.sentence(&dice, 6) }.joined(separator: " "))]])
        project.language = "de"
        let book = try PrintedPages(project, design: .screenplay(.a4))
        #expect(book.lines(book.pages[1]).first == "ILSE" && book.lines(book.pages[0]).last?.hasSuffix(".") == true)
    }

    @Test func numbersBeginOnTheSecondPageOfAScreenplay() throws {
        let film = try PrintedPages(try long(.screenplay, seed: 1), design: .screenplay(.a4)), play = try PrintedPages(try long(.stagePlay, seed: 1), design: .stagePlay(.a4))
        #expect(film.pages.prefix(3).map(\.number) == [nil, 2, 3] && play.pages.prefix(3).map(\.number) == [1, 2, 3])
    }

    @Test func aScriptHasNothingToChooseButItsPaper() throws {
        var project = Project(id: Book().project.id, form: .screenplay)
        let british = Locale(identifier: "en_GB"), american = Locale(identifier: "en_US")
        #expect(PageChoice(project, in: british).design == .screenplay(.a4) && PageChoice(project, in: american).design == .screenplay(.letter))
        #expect(PageChoice(project, in: british).all.map(\.shortName) == ["Screenplay, A4", "Screenplay, US Letter"])
        // A book's size means nothing here, and what was chosen for a script is kept.
        PageChoice(.book, .a5).save(in: &project)
        #expect(PageChoice(project, in: british).design == .screenplay(.a4))
        PageChoice(project, in: british).all[1].save(in: &project)
        #expect(PageChoice(project, in: british).design == .screenplay(.letter))
        project.form = .stagePlay
        #expect(PageChoice(project).design == .stagePlay(.letter))
        // Paper that is no paper for a script.
        let small = PageDesign.Size.a5, large = PageDesign.Size(width: 842, height: 1191)
        for paper in [small, large] { #expect(PageChoice(project).design(on: paper) == .stagePlay(.letter)) }
        #expect(PageChoice(project).design(on: .a4) == .stagePlay(.a4))
    }

    /// Pictures and footnotes in every place, in any language: nothing is lost, and every page ends.
    @Test(arguments: [0, 1]) func anythingCanStandInAScript(_ form: Int) throws {
        let (id, design) = Self.forms[form]
        for seed in 300..<340 {
            var maker = RandomBook(seed: UInt64(seed))
            let project = try maker.make(id), book = try PrintedPages(project, design: design(.a4), pictures: RandomBook.picture)
            for page in book.pages { for line in page.lines { #expect(line.y <= 720.5, "seed \(seed)") } }
            var last: [BlockID: Int] = [:]
            for (index, page) in book.pages.enumerated() {
                for line in page.lines {
                    guard let block = book.texts[line.text].block, let section = book.texts[line.text].section, let own = book.texts[line.text].source(of: line.range) else { continue }
                    #expect(own.lowerBound >= last[block] ?? 0, "seed \(seed)")
                    last[block] = own.upperBound
                    #expect(book.page(of: BookPlace(section: section, block: block, range: own)) == index, "seed \(seed)")
                }
            }
        }
    }
}
