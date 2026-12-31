import Foundation
import NaturalLanguage
import ProjectModel
import Renaming
import StoryMemory

/// A small story as a project, with what should become of each marked name. `Fixtures/README.md` describes the marks.
struct Story {
    enum Outcome: Hashable { case changes, onlyTheAuthorKnows, stays }

    struct Mark: Hashable {
        var place: TextPlace
        var range: Range<Int>
        var old: String
        var new: String?
        var outcome: Outcome
    }

    var project: Project
    var marks: [Mark] = []
    var forms: [NameForm] = []
    var suggested: [Suggestion.Name] = []
    /// What a new name breaks: the kind, and the words that show it.
    var nearby: [(kind: String, words: String)] = []
    var ids = IdentityMaker(Dice(seed: 5))
    private var items: [String] = []
    private var only: [String] = []

    static func named(_ name: String) throws -> Story {
        let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/\(name).txt")
        return try Story(String(contentsOf: file, encoding: .utf8))
    }

    /// - Parameters:
    ///   - rename: "Marta Vance > Edda Holm; Marta > Edda", the full name first.
    ///   - people: as `people:` in a file.
    init(_ text: String, rename: String, people: String = "", only: String = "", language: LanguageTag = "en", form: FormID = .novel) throws {
        let names = rename.components(separatedBy: "; "), forms = names.dropFirst().map { "form: \($0)" }.joined(separator: "\n")
        let old = names[0].components(separatedBy: " > ")[0]
        try self.init("\(text)\n===\nrename: \(names[0])\n\(forms)\npeople: \(people.isEmpty ? old : people)\nitem: \(old)\nonly: \(only)", language: language, form: form)
    }

    init(_ file: String, language: LanguageTag = "en", form: FormID = .novel) throws {
        project = Project(id: ids.make(), language: language, form: form)
        let parts = file.components(separatedBy: "\n===\n")
        try addText(parts[0].hasPrefix("#") ? parts[0] : "# \n" + parts[0])
        for line in parts[1].split(separator: "\n") {
            let sides = line.components(separatedBy: ": "), value = sides.dropFirst().joined(separator: ": ").trimmingCharacters(in: .whitespaces)
            let list = value.components(separatedBy: "; ").filter { !$0.isEmpty }
            switch sides[0] {
            case "rename", "form":
                let words = value.components(separatedBy: " >"), new = words[1].trimmingCharacters(in: .whitespaces)
                let count = words[0].split(separator: " ").count
                let role: NameForm.Role = sides[0] == "rename" ? .full : words[0].contains(".") ? .titled : count > 1 ? .other
                    : forms[0].old.hasPrefix(words[0]) ? .first : forms[0].old.hasSuffix(words[0]) ? .last : .other
                forms.append(NameForm(role, words[0], to: new.isEmpty ? nil : new))
            case "people", "places":
                suggested += list.map {
                    let same = $0.components(separatedBy: " = ")
                    return .init(same[0], sides[0] == "people" ? .person : .place, sameAs: same.count > 1 ? same[1] : nil)
                }
            case "item": items = list
            case "only": only = list
            case "nearby":
                let words = value.components(separatedBy: " | ")
                nearby.append((words[0], words[1]))
            default: break
            }
        }
        let isPlace = suggested.contains { $0.written == items[0] && $0.kind == .known(.place) }
        let item = project.addItem(ExactString(items[0]), foundAs: isPlace ? .place : .person, ids: &ids)
        try project.updateItem(item) { [items] in $0.otherNames = items.dropFirst().map { .init(ExactString($0)) } }
        for name in only { project.keep(.onlyOne(name, in: project.worlds[0].id), ids: &ids) }
    }

    private mutating func addText(_ text: String) throws {
        for chapter in ("\n" + text).components(separatedBy: "\n# ").dropFirst() {
            var lines = chapter.replacingOccurrences(of: "\\\n", with: "\u{2028}").components(separatedBy: "\n")
            let id = try project.addSection(role: .chapter, ids: &ids)
            var header = project.sections[id]!.header
            header.title = ExactString(plain(lines.removeFirst(), .sectionTitle(id)))
            var opening: [TextBlock] = [], scenes: [ProjectScene] = []
            for line in lines where !line.isEmpty {
                let isMarked = line.dropFirst().first == " " && "~^|>»".contains(line.first!) || line.hasPrefix("## ")
                let body = isMarked ? String(line.drop { $0 != " " }.dropFirst()) : line
                switch isMarked ? String(line.prefix { $0 != " " }) : "" {
                case "##":
                    let scene: SceneID = ids.make()
                    scenes.append(ProjectScene(id: scene, title: ExactString(plain(body, .sceneTitle(scene))), blocks: []))
                case "~":
                    let scene = scenes.removeLast()
                    scenes.append(ProjectScene(id: scene.id, title: scene.title, note: ExactString(plain(body, .sceneNote(scene.id))), blocks: []))
                case "^":
                    let note: BlockID = ids.make(), footnote = Footnote(id: ids.make(), content: [block(body, note, .paragraph)])
                    func adding(_ block: TextBlock) -> TextBlock { TextBlock(header: block.header, inlines: block.inlines + [.footnote(footnote)]) }
                    if let scene = scenes.last {
                        scenes[scenes.count - 1] = ProjectScene(header: scene.header, blocks: scene.blocks.dropLast() + [adding(scene.blocks.last!)])
                    } else { opening[opening.count - 1] = adding(opening.last!) }
                case let kind:
                    let new = block(body, ids.make(), kind == "|" ? .verse : kind == ">" ? .letter : kind == "»" ? .quote : .paragraph)
                    if let scene = scenes.last {
                        let old = scene.blocks.filter { $0.length > 0 }
                        scenes[scenes.count - 1] = ProjectScene(header: scene.header, blocks: old + [new])
                    } else { opening.append(new) }
                }
            }
            try project.setSection(ProjectSection(header: header, opening: opening, scenes: scenes))
        }
    }

    /// Takes the marks out and remembers where they were.
    private mutating func plain(_ text: String, _ place: TextPlace) -> String {
        var result = "", rest = text[...]
        while let open = rest.firstIndex(of: "{"), let close = rest[open...].firstIndex(of: "}") {
            result += rest[..<open]
            let sides = rest[rest.index(after: open)..<close].components(separatedBy: ">"), start = result.replacingOccurrences(of: "*", with: "").utf16.count
            let isOpen = sides.count > 1 && sides[1].hasSuffix("?")
            marks.append(Mark(
                place: place, range: start..<start + sides[0].utf16.count, old: sides[0], new: sides.count > 1 ? (isOpen ? String(sides[1].dropLast()) : sides[1]) : nil,
                outcome: sides.count == 1 ? .stays : isOpen ? .onlyTheAuthorKnows : .changes
            ))
            result += sides[0]
            rest = rest[rest.index(after: close)...]
        }
        return result + rest
    }

    private mutating func block(_ text: String, _ id: BlockID, _ kind: BlockKind) -> TextBlock {
        // A "^" at the end only shows where the footnote goes.
        let marked = text.hasSuffix("^") ? String(text.dropLast()) : text
        let pieces = plain(marked, .block(id)).components(separatedBy: "*")
        return TextBlock(header: BlockHeader(id: id, kind: kind), inlines: pieces.enumerated().map {
            .text(ExactString($1), $0 % 2 == 1 ? Marks(styles: [.emphasis]) : .none)
        })
    }

    var item: ItemID { project.items[0].id }

    func record(of project: Project? = nil, adding names: [Suggestion.Name] = []) async -> StoryRecord {
        let project = project ?? self.project
        return await MemoryReader(suggester: Namer(names: suggested + names)).read(project, answers: project.authorAnswers).record
    }

    /// With words whose kind the tests know, unless a test asks for another tagger.
    func plan(_ renamer: Renamer = .withKnownWords) async -> RenamePlan { renamer.plan(NewName(item, forms), in: project, record: await record()) }
}

/// The words of the tests and their kinds, the same on every Mac. A word that isn't here is a verb, which raises no doubt.
final class KnownWords: WordTagger {
    private static let kinds: [NLTag: String] = [
        .determiner: "the a an every no another his",
        .noun: "day soup petals boy letter others model cinnamon hope sort god",
        .adjective: "good last true young tired honest born small cold",
        .adverb: "very truly again slowly then there",
        .pronoun: "he she it they who him",
        .preposition: "in at to of from by about on",
        .conjunction: "and that because",
        .number: "one two",
        .placeName: "paris virginia sydney florence texas",
    ]
    private static let table = Dictionary(kinds.flatMap { kind, words in words.split(separator: " ").map { (String($0), kind) } }, uniquingKeysWith: { first, _ in first })

    func tag(at position: Int, in text: String, _ scheme: NLTagScheme, language: String) -> NLTag? {
        guard language == "en", let word = Words.read(text).first(where: { $0.range.contains(position) }) else { return nil }
        let kind = Self.table[word.key.lowercased()]
        if scheme == .nameType { return kind == .placeName ? kind : word.isCapitalised && kind == nil ? .personalName : .otherWord }
        return kind == .placeName ? .noun : kind ?? (word.isCapitalised ? .noun : .verb)
    }
}

/// A Mac without data for the language. This is all it says.
final class NoWords: WordTagger {
    func tag(at position: Int, in text: String, _ scheme: NLTagScheme, language: String) -> NLTag? { scheme == .nameType ? .other : .otherWord }
}

extension Renamer {
    static let withKnownWords = Renamer(tagger: { KnownWords() })
}

struct Namer: NameSuggester {
    let names: [Suggestion.Name]
    let fingerprint = "namer"
    func suggest(_ request: SuggestionRequest) async throws -> Suggestion {
        Suggestion(names: names.filter { request.passage.contains($0.written) })
    }
}

extension Project {
    /// All words, one text to a line.
    var words: String { texts.map(\.text.string).joined(separator: "\n") }
}

/// The same numbers every time for the same seed.
struct Dice: RandomNumberGenerator, Sendable {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
