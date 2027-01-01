import Foundation
import ProjectModel

/// The same numbers every time for the same seed.
public struct Dice: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(_ seed: UInt64) { state = seed }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}

/// A book of any length with people, places, dates and things said about them. Every word was invented for this.
public enum PracticeBook {
    static let people = [
        "Mara Voss", "Tobin Hale", "Ilse Brandt", "Oskar Lind", "Greta Holm", "Pim Arden", "Josefa Quill", "Anton Reeve", "Wanda Sorrel",
        "Corin Vale", "Hester Dunmore", "Lucan Frey", "Nell Tarrow", "Edda Marsh", "Rufus Penhale", "Sunniva Crane", "Balthasar Coy",
        "Ottilie Fern", "Magnus Thorne", "Delphine Roe", "Jory Blackwood", "Selma Winter", "Casimir Bell", "Thea Garland",
    ]
    static let places = ["Larkhouse", "Upper Sallow", "Fennick", "Vell", "Morrow Bay", "Sandholt", "Tarn Mill", "Ostrey", "Hollin Quay", "Eastering"]
    private static let colours = ["red", "black", "grey", "fair", "brown"]
    private static let trades = ["a clockmaker", "a baker", "the harbour master", "a nurse", "a glazier", "a schoolteacher"]
    private static let things = ["a pocket watch", "a dented flask", "a brass key", "a blue notebook", "a walking stick"]
    private static let fillers = [
        "By the time the ferry turned, the tide had already taken the lower path.", "Someone had left a kettle singing on the stove.",
        "The rain went on being polite about it.", "There was salt in everything, even the bread.",
        "Nobody would say whose coat it was, and nobody asked twice.", "The clock struck a number that did not exist.",
        "A door stood open that ought to have been locked, and the light on the point stayed dark.",
        "Two boats came in without their lamps, which suited everyone but the cat.",
    ]

    /// The names a careful reader would find: everyone in full and by first name, and every place.
    public static let names: [String] = people + people.map { String($0.split(separator: " ")[0]) } + places
    static let placeNames = Set(places)

    static func sentence(_ dice: inout Dice) -> String {
        func pick(_ list: [String]) -> String { list.randomElement(using: &dice)! }
        func somebody() -> String {
            let name = pick(people)
            return Int.random(in: 0..<3, using: &dice) == 0 ? name : String(name.split(separator: " ")[0])
        }
        switch Int.random(in: 0..<24, using: &dice) {
        case 0: return "\(somebody()) had \(pick(colours)) hair."
        case 1: return "\(somebody()) was \(pick(trades))."
        case 2: return "\(somebody()) carried \(pick(things)) everywhere."
        case 3: return "\(pick(places)) smelled of tar and old rope."
        case 4: return "In \(Int.random(in: 1898...1931, using: &dice)) \(somebody()) had left \(pick(places)) for good."
        case 5: return "\(Int.random(in: 2...9, using: &dice)) years later \(somebody()) came back."
        case 6...10: return "“You never said,” said \(somebody()), and \(somebody()) looked at the floor."
        case 11...13: return "\(somebody()) walked down to \(pick(places)) before the bells."
        default: return pick(fillers)
        }
    }

    static func paragraph(_ dice: inout Dice) -> String {
        (0..<Int.random(in: 2...8, using: &dice)).map { _ in sentence(&dice) }.joined(separator: " ")
    }

    public static func project(chapters: Int, wordsPerChapter: Int, scenes: Int = 4, seed: UInt64 = 11) throws -> Project {
        var dice = Dice(seed), ids = IdentityMaker(Dice(seed + 1))
        var project = Project(id: ids.make(), title: "The Salt Road")
        for number in 1...chapters {
            let id = try project.addSection(role: .chapter, title: ExactString("Chapter \(number)"), ids: &ids)
            guard let header = project.sections[id]?.header else { continue }
            let scenes = (0..<scenes).map { _ -> ProjectScene in
                var blocks: [TextBlock] = [], count = 0
                while count < wordsPerChapter / scenes {
                    let text = paragraph(&dice)
                    count += text.split(separator: " ").count
                    blocks.append(TextBlock(id: ids.make(), text: ExactString(text)))
                }
                return ProjectScene(id: ids.make(), blocks: blocks)
            }
            try project.setSection(ProjectSection(header: header, scenes: scenes))
        }
        return project
    }

    /// A book of scenes that are written out. A line that begins with "= " is the title of its scene, and an empty line begins a paragraph.
    /// - Parameter loose: scenes without a place in the book.
    public static func book(_ chapters: [(title: String, scenes: [String])], loose: [String] = [], language: LanguageTag = "en", seed: UInt64 = 5) throws -> Project {
        var ids = IdentityMaker(Dice(seed)), project = Project(id: ids.make(), title: "Trial", language: language)
        func scene(_ text: String) -> ProjectScene {
            var parts = text.components(separatedBy: "\n\n"), title = ""
            if parts[0].hasPrefix("= ") { title = String(parts.removeFirst().dropFirst(2)) }
            return ProjectScene(id: ids.make(), title: ExactString(title), blocks: parts.map { TextBlock(id: ids.make(), text: ExactString($0)) })
        }
        for chapter in chapters {
            let id = try project.addSection(role: .chapter, title: ExactString(chapter.title), ids: &ids)
            try project.setSection(ProjectSection(header: project.sections[id]!.header, scenes: chapter.scenes.map(scene)))
        }
        for text in loose {
            let id = try project.addSection(role: .loose, in: .unplaced, ids: &ids)
            try project.setSection(ProjectSection(header: project.sections[id]!.header, scenes: [scene(text)]))
        }
        return project
    }
}
