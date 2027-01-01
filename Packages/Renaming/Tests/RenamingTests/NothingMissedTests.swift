import ProjectModel
import Renaming
import StoryMemory
import Testing

/// One rule, for whatever somebody is called and however it is written: after a change, every place that was them has the new
/// name, or is in the plan with the old one, and nothing else in the book is any different.
struct NothingMissedTests {
    private static let around: [(language: LanguageTag, before: [String], after: [String])] = [
        ("en", ["Old", "old", "Young", "Little", "Big", "Poor", "poor old", "Dear", "Uncle", "Aunt", "Captain", "Dr.", "Dr", "Mrs.", "Poor Aunt"], ["the elder", "the Younger", "Jr."]),
        ("de", ["Alte", "alten", "Junge", "Kleine", "Arme", "Liebe", "Frau", "Onkel"], ["der Ältere", "die Jüngere"]),
        ("fr", ["Vieux", "Jeune", "Petite", "pauvre", "Chère", "Mme", "Oncle"], ["la jeune"]),
        ("es", ["Vieja", "Joven", "Pequeño", "Pobre", "Querida", "Doña"], ["el Viejo"]),
        ("it", ["Vecchio", "Piccola", "Povero", "Cara", "Zia"], ["il Vecchio"]),
        ("pt", ["Velha", "Jovem", "Pequeno", "Pobre", "Tio"], ["o Velho"]),
    ]

    private struct Case {
        var project: Project
        var suggested: [Suggestion.Name] = []
        /// Where the person is, by paragraph.
        var places: [(block: BlockID, range: Range<Int>, written: String)] = []
        var words: [String]
        var ids = IdentityMaker(Dice(seed: 3))
        var who: String
    }

    private static func make(_ dice: inout Dice) throws -> Case {
        func one<T>(_ all: [T]) -> T { all.randomElement(using: &dice)! }
        let isScript = Bool.random(using: &dice), around = one(Self.around), first = one(["Marta", "Ilse", "Soren", "Élodie", "Jo"])
        let family = one(["Vance", "Young", "van Dell", "O’Neil", "Holm"]), nickname = "Tilly"
        var ids = IdentityMaker(Dice(seed: dice.next()))
        var result = Case(project: Project(id: ids.make(), language: around.language, form: isScript ? .screenplay : .novel), words: around.before + around.after, who: first)
        let hasFamily = Bool.random(using: &dice), isOnlyEver = Int.random(in: 0..<8, using: &dice) == 0, before = one(around.before), after = one(around.after)
        // What the book calls them. Somebody may never be anything but "Old Tom".
        var called = isOnlyEver ? ["\(before) \(first)"] : [first, first, "\(before) \(first)", "\(one(around.before)) \(first)", "\(first) \(after)"]
        if hasFamily, !isOnlyEver { called += ["\(first) \(family)", "\(before) \(first) \(family)", "\(first) Ann \(family)"] }
        if Bool.random(using: &dice) { called += called.map { $0.uppercased() } }
        // In another language the words between would be taken for names.
        let lines = around.language == "en"
            ? ["@ sat by the lamp.", "Then @ sighed.", "“No,” said @.", "Nobody spoke to @ that night.", "The hat was @’s.", "“Come here, @!”", "Greta met @ and Marek.", "Soft rain fell on the mill."]
            : ["@ …", "“@!”", "… @.", "Greta, @, Marek.", "— @ 7.", "…"]
        let section = try result.project.addSection(role: ProjectForm.named(result.project.form).bodyRoles[0], ids: &ids)
        var blocks: [TextBlock] = []
        for _ in 0..<Int.random(in: 6..<24, using: &dice) {
            let id: BlockID = ids.make(), kind: BlockKind = !isScript ? .paragraph : one([.action, .cue, .dialogue, .sceneHeading])
            var name = one(called), line = switch kind { case .cue: one(["@", "@ (V.O.)"]); case .sceneHeading: "INT. @’S KITCHEN - NIGHT"; default: one(lines) }
            // The page shows these in capitals, so nobody sees how they were typed.
            if kind == .cue, Bool.random(using: &dice) { (name, line) = (name.lowercased(), line.lowercased()) }
            let sides = line.components(separatedBy: "@")
            if sides.count == 2 { result.places.append((id, sides[0].utf16.count..<(sides[0] + name).utf16.count, name)) }
            blocks.append(TextBlock(id: id, kind: kind, text: ExactString(line.replacingOccurrences(of: "@", with: name))))
        }
        if Bool.random(using: &dice), !isScript {
            blocks.append(TextBlock(id: ids.make(), kind: .paragraph, text: ExactString("Nobody but Greta called her \(nickname).")))
            result.suggested.append(.init(nickname, .person, sameAs: first))
        }
        try result.project.setSection(ProjectSection(header: result.project.sections[section]!.header, scenes: [ProjectScene(id: ids.make(), blocks: blocks)]))
        // A model lists them as they are written, or leaves out everything around the name.
        let listsAll = Bool.random(using: &dice)
        result.suggested += Set(called + ["Greta", "Marek"]).sorted().filter { name in listsAll || !around.before.contains { name.lowercased().hasPrefix($0.lowercased()) } }.map { .init($0, .person) }
        result.ids = ids
        return result
    }

    @Test("Every place that was somebody has the new name or is in the plan with the old one, and nothing else changes", arguments: 0..<400)
    func nothingMissed(_ seed: Int) async throws {
        var dice = Dice(seed: UInt64(seed)), one = try Self.make(&dice)
        let reader = MemoryReader(suggester: Namer(names: one.suggested), finder: Bool.random(using: &dice) ? NameFinder() : nil)
        let record = await reader.read(one.project, answers: one.project.authorAnswers).record
        guard let entity = record.entities.filter({ $0.names.contains { $0.text.contains(one.who) } }).max(by: { $0.mentions.count < $1.mentions.count }) else { return }
        let typed = ["Wilma", "Wilma Brandt", "Old Wilma", "Dr. Wilma Brandt", "Wilma van Brandt"].randomElement(using: &dice)!
        let name = NewName(for: entity, in: record, to: typed)
        let settled = Bool.random(using: &dice) ? Set(name.forms.map(\.old)) : []
        let plan = Renamer.withKnownWords.plan(name, in: one.project, record: record, settled: settled)
        let shown = plan.sure + plan.ownNotes + plan.look
        let agreed = shown.filter { $0.new != nil && Int.random(in: 0..<4, using: &dice) > 0 }
        var after = one.project
        try plan.apply(agreed, to: &after)

        // Only the places the author agreed to are different, and they read as the plan said.
        let now = Dictionary(uniqueKeysWithValues: after.texts.map { ($0.place, $0.text.string) })
        #expect(after.texts.count == one.project.texts.count)
        for text in one.project.texts {
            var expected = Array(text.text.string.utf16)
            for entry in agreed.filter({ $0.place == text.place }).sorted(by: { $0.range.lowerBound > $1.range.lowerBound }) { expected.replaceSubrange(entry.range, with: Array(entry.new!.utf16)) }
            #expect(now[text.place] == String(decoding: expected, as: UTF16.self))
        }
        // Wherever they stand by a name, as the memory has it.
        for mention in entity.mentions where !mention.passage.quote.string.split(separator: " ").allSatisfy({ $0.first!.isLowercase }) {
            #expect((shown + plan.kept).contains { $0.place == .block(mention.passage.block) && $0.range.overlaps(mention.passage.range) }, "\(mention.passage.quote)")
        }
        // And wherever they do, whether the memory saw it or not.
        // Nobody says so of a name that the memory knows as another one's, where this one is only ever "old" with it.
        let isAnothers = !name.forms.contains { $0.old == one.who }
        for place in one.places where !isAnothers {
            let here = (shown + plan.kept).filter { $0.place == .block(place.block) && $0.range.overlaps(place.range) }
            #expect(!here.isEmpty, "“\(place.written)” is passed over: \(entity.names.map(\.text)) → \(typed), \(name.forms.map { "\($0.old)>\($0.new ?? "-")" })")
            // Words around the name are not the name.
            guard place.written.lowercased() != name.full?.old.lowercased() else { continue }
            let text = Array(one.project.texts.first { $0.place == .block(place.block) }!.text.string.utf16), changing = here.filter { $0.new != nil }.sorted { $0.range.lowerBound < $1.range.lowerBound }
            guard let first = changing.first, first.range.lowerBound >= place.range.lowerBound else { continue }
            let reads = changing.reduce(into: (at: place.range.lowerBound, words: "")) { $0 = ($1.range.upperBound, $0.words + String(decoding: text[$0.at..<$1.range.lowerBound], as: UTF16.self) + $1.new!) }.words
            let said = NameParts(place.written, record.nameWords).before.joined(separator: " "), all = "“\(place.written)” → “\(reads)” \(entity.names.map(\.text)) → \(typed), \(name.forms.map { "\($0.old)>\($0.new ?? "-")" })"
            #expect(reads.lowercased().hasPrefix(said.lowercased()), "\(all)")
            #expect(reads.lowercased().contains(NameParts(typed, record.nameWords).name[0].lowercased()), "\(all)")
        }
    }
}
