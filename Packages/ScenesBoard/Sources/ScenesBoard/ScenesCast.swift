import AppKit
import BoardSurface
import PinboardPage
import ProjectModel
import ProjectSession
import StoryFacts
import StoryMemory
import StoryReading
import StoryTime

/// Who has a line on the board, and what its stops are. Worked out from one reading, and nothing of its own.
struct ScenesCast {
    struct Row {
        let who: Who
        let name: String
        let shortName: String?
        let kind: String, icon: String
        let color: NSColor
        /// In how many stops they are, the ones without a place in the book among them.
        let count: Int
    }

    /// A scene, or in a very long book a chapter.
    struct Stop {
        let id: BoardID
        /// The scene's title or how it begins. Empty where the stop is a chapter.
        let title: String
        let section: SectionID
        let isLoose: Bool
        /// Whoever is there, in the order they come.
        let who: [Who]
        /// Where the book names them in it.
        let words: [Who: [Passage]]
        /// "Nine years earlier", where it begins with that.
        let time: String?
        /// The story says nothing of them here, for certain.
        let isWithout: (Who) -> Bool
    }

    /// From top to bottom.
    private(set) var rows: [Row] = []
    /// Whose line is red: whoever is in the most scenes, if that is at least half of them.
    private(set) var main: Who?
    /// In the order of the book, and those without a place in it at the end.
    private(set) var stops: [Stop] = []
    /// Who has no line, with the number of their stops. Who is there most comes first.
    private(set) var others: [(who: Who, name: String, count: Int)] = []
    private(set) var isByChapter = false
    /// There is something to read, and the rules know none of its languages.
    private(set) var isUnread = false
    /// By chapter or by scene is a choice only where a book has both.
    private(set) var isLong = false

    /// More lines than this can't be told apart.
    static let mostRows = 8
    /// With more scenes the stops are chapters, until the author asks for the scenes.
    static let mostScenes = 60

    static var nobody: ScenesCast { ScenesCast() }
    private init() {}

    var word: String { isByChapter ? "chapter" : "scene" }
    func counted(_ count: Int) -> String { count == 1 ? "1 \(word)" : "\(count) \(word)s" }
    func common(_ one: Who, _ two: Who) -> Int { stops.count { $0.who.contains(one) && $0.who.contains(two) } }

    /// - Parameters:
    ///   - showsScenes: the author's wish for a long book.
    ///   - brought: whom the author wants to see beside those who are there most.
    init(_ reading: BookReading, in project: Project, showsScenes: Bool, brought: [Who] = []) {
        let scenes = reading.scenes(), placed = scenes.filter { !$0.isLoose }
        isUnread = !scenes.isEmpty && scenes.allSatisfy(\.isUnread)
        isLong = placed.count > Self.mostScenes && Set(placed.map(\.section)).count > 1 && Set(placed.map(\.section)).count < placed.count
        isByChapter = isLong && !showsScenes
        stops = isByChapter ? Self.chapters(placed) + scenes.filter(\.isLoose).map { Self.stop($0, in: project) } : scenes.map { Self.stop($0, in: project) }

        var counts: [Who: Int] = [:], order: [Who] = []
        for stop in stops {
            for one in stop.who {
                if counts[one] == nil { order.append(one) }
                counts[one, default: 0] += 1
            }
        }
        let first = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        let ranked = order.sorted { (counts[$1]!, first[$0]!) < (counts[$0]!, first[$1]!) }
        // Whoever is in one scene only has no line to draw.
        var shown = Array(ranked.filter { counts[$0]! > 1 }.prefix(Self.mostRows))
        shown += brought.filter { counts[$0] != nil && !shown.contains($0) }
        let most = shown.first
        main = most.flatMap { counts[$0]! * 2 >= stops.count ? $0 : nil }
        others = ranked.filter { !shown.contains($0) }.map { ($0, Self.name($0, reading), counts[$0]!) }

        // Who shares most with whoever is there most stands next to them, and then whoever shares most with the one at the edge.
        guard let most else { return }
        var above: [Who] = [], below: [Who] = []
        for one in shown.dropFirst().enumerated().sorted(by: { (common($1.element, most), $0.offset) < (common($0.element, most), $1.offset) }).map(\.element) {
            let up = common(one, above.last ?? most), down = common(one, below.last ?? most)
            if above.count > below.count || above.count == below.count && down > up { below.append(one) } else { above.append(one) }
        }
        rows = (above.reversed() + [most] + below).map { one in
            let name = Self.name(one, reading)
            guard case .item(let id) = one, let entity = reading.entity(id) else {
                let person = project.kind(of: .item(ItemID(UUID())), finding: .person)
                return Row(who: one, name: name, shortName: nil, kind: person?.name.string ?? "Person", icon: person?.icon.name.string ?? "person", color: person?.color.chosen ?? .systemPurple, count: counts[one]!)
            }
            let look = SubjectLook(found: name, .item(id), .person, in: project)
            return Row(
                who: one, name: name, shortName: entity.names.first { $0.judgement.reasons.contains(.firstName) }?.text, kind: look.kind, icon: look.icon, color: look.color, count: counts[one]!
            )
        }
    }

    static func name(_ one: Who, _ reading: BookReading) -> String {
        guard case .item(let id) = one, let entity = reading.entity(id) else { return "The narrator" }
        return reading.title(entity)
    }

    private static func stop(_ scene: StoryScene, in project: Project) -> Stop {
        let section = project.sections[scene.section], own = scene.scene.flatMap { id in section?.scenes.first { $0.id == id } }
        var title = own.map(SectionNames.name) ?? ""
        // A chapter without scenes is one, and its name is above it already.
        if own == nil, section?.scenes.isEmpty == false { title = "The beginning" }
        return Stop(
            id: BoardID("stop \(scene.id)"), title: title, section: scene.section, isLoose: scene.isLoose, who: scene.who, words: scene.words,
            time: scene.goesBack.map { $0.quote.string }, isWithout: scene.isWithout
        )
    }

    /// Somebody is in a chapter if they are in two of its scenes, or in the only one.
    private static func chapters(_ scenes: [StoryScene]) -> [Stop] {
        var order: [SectionID] = [], inside: [SectionID: [StoryScene]] = [:]
        for scene in scenes {
            if inside[scene.section] == nil { order.append(scene.section) }
            inside[scene.section, default: []].append(scene)
        }
        return order.map { section in
            let all = inside[section]!, least = min(2, all.count)
            var counts: [Who: Int] = [:], who: [Who] = []
            for one in all.flatMap(\.who) {
                counts[one, default: 0] += 1
                if counts[one] == 1 { who.append(one) }
            }
            return Stop(
                id: BoardID("chapter \(section)"), title: "", section: section, isLoose: false, who: who.filter { counts[$0]! >= least },
                words: all.reduce(into: [:]) { $0.merge($1.words) { $0 + $1 } }, time: nil, isWithout: { one in all.allSatisfy { $0.isWithout(one) } }
            )
        }
    }
}
