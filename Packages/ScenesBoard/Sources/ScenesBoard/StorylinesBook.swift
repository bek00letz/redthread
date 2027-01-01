import Foundation
import ProjectModel
import ProjectSession
import StoryMemory

/// The book as the board of storylines shows it: what is in the sidebar, with how long it is and which storylines it is in. It knows
/// nothing about where anything is drawn.
struct StorylinesBook: Equatable {
    /// A scene, or a chapter that isn't divided.
    struct Stop: Equatable {
        let item: ContentsItem.ID
        /// Empty for a chapter, which says its own title.
        let title: String
        let words: Int
        /// The words of the book that say it goes back in time.
        let time: String?
        let isUnwritten: Bool
        /// Storylines, by their place in `lines`.
        let on: Set<Int>
        let isLoose: Bool
        let chapter: Int
    }

    struct Chapter: Equatable {
        let id: SectionID
        /// Beside its title. Empty where the title says it, or is nothing but the name.
        let number: String
        let title: String
        /// "Chapter 3 · The ledger".
        let name: String
        let words: Int
        let stops: Range<Int>
        let isLoose: Bool
        /// A part that has nothing but chapters in it is a heading.
        var isHeading: Bool { stops.isEmpty && words == 0 }
    }

    struct Line: Equatable {
        let label: SceneLabel
        /// Where it comes out. Nil while it is open.
        let end: Int?
        /// Where it is, in the order of the book. A scene without a place in the book is at the end.
        let stops: [Int]
        var name: String { label.name.string }
    }

    private(set) var chapters: [Chapter] = [], stops: [Stop] = [], lines: [Line] = []

    static let nothing = StorylinesBook()
    private init() {}

    /// - Parameters:
    ///   - times: what the reading found, by scene, or by chapter where it isn't divided.
    ///   - order: the storylines as they stand now. New ones come after them.
    init(_ project: Project, _ contents: Contents, _ counts: WordCounts, times: [Subject: String], order: [LabelID]) {
        let known = project.storylines, numbers = project.sectionNumbers
        var worn: [Set<LabelID>] = [], found: [(item: ContentsItem.ID, title: String, words: Int, time: String?, isUnwritten: Bool, isLoose: Bool, chapter: Int)] = []
        func add(_ item: ContentsItem.ID, _ title: String, _ words: Int, _ isUnwritten: Bool, _ isLoose: Bool, _ labels: Set<LabelID>) {
            found.append((item, title, words, item.subject.flatMap { times[$0] }, isUnwritten, isLoose, chapters.count))
            worn.append(labels)
        }
        func walk(_ items: [ContentsItem], _ isLoose: Bool, _ around: Set<LabelID>) {
            for item in items {
                guard case .section(let id) = item.id, let section = project.sections[id], !Pieces.outsideTheStory.contains(section.header.role) else { continue }
                let labels = around.union(item.labels.map(\.id)), start = found.count
                let scenes = item.children.filter { if case .scene = $0.id { true } else { false } }, inside = item.children.filter { if case .section = $0.id { true } else { false } }
                func length(_ id: SectionID) -> Int { counts.words(in: .section(id)) ?? 0 }
                let words = max(0, length(id) - inside.compactMap(\.id.section).reduce(0) { $0 + length($1) })
                let own = item.id, title = item.title
                for scene in scenes {
                    guard case .scene(let one, _) = scene.id else { continue }
                    add(scene.id, scene.title, counts.words(in: .scene(one)) ?? 0, scene.isUnwritten, isLoose, labels.union(scene.labels.map(\.id)))
                }
                if scenes.isEmpty {
                    if inside.isEmpty {
                        add(own, "", words, item.isUnwritten, isLoose, labels)
                    } else if let only = section.scenes.first, section.scenes.count == 1, words > 0 {
                        // The part has words of its own. What is said of them isn't said of its chapters.
                        add(.scene(only.id, in: id), "", words, false, isLoose, labels.union(only.header.record.labels))
                    }
                }
                let number = item.nameBeside == nil || isLoose ? nil : numbers[id].map(String.init)
                chapters.append(Chapter(
                    id: id, number: number ?? "", title: title, name: item.hasOwnTitle ? item.nameBeside.map { "\($0) · \(title)" } ?? title : title, words: words,
                    stops: start..<found.count, isLoose: isLoose
                ))
                walk(inside, isLoose, labels)
            }
        }
        for zone in contents.zones {
            guard case .zone(let kind) = zone.id, kind != .unplaced else { continue }
            walk(zone.children, false, [])
        }
        if let loose = contents.zones.first(where: { $0.id == .zone(.unplaced) }) { walk(loose.children, true, []) }

        // By where they begin. Whatever is on the board already stays where it is.
        func first(_ label: SceneLabel) -> Int { worn.firstIndex { $0.contains(label.id) } ?? .max }
        let held = order.compactMap { id in known.first { $0.id == id } }
        let all = held + known.enumerated().filter { !order.contains($0.element.id) }.sorted { (first($0.element), $0.offset) < (first($1.element), $1.offset) }.map(\.element)
        stops = found.indices.map { index in
            let one = found[index]
            return Stop(
                item: one.item, title: one.title, words: one.words, time: one.time, isUnwritten: one.isUnwritten, on: Set(all.indices.filter { worn[index].contains(all[$0].id) }),
                isLoose: one.isLoose, chapter: one.chapter
            )
        }
        lines = all.enumerated().map { index, label in
            let here = stops.indices.filter { stops[$0].on.contains(index) }, end = project.end(of: label.id)
            return Line(label: label, end: end.flatMap { end in stop(of: end, in: project) }.flatMap { here.contains($0) ? $0 : nil }, stops: here)
        }
    }

    /// The stop that stands for a scene or a chapter. A chapter that was divided since stands for its last scene.
    private func stop(of subject: Subject, in project: Project) -> Int? {
        if let index = stops.firstIndex(where: { $0.item.subject == subject }) { return index }
        let section: SectionID? = subject.form == .section ? SectionID(subject.uuid) : project.section(of: .scene(SceneID(subject.uuid)))
        return stops.lastIndex { $0.item.section == section }
    }

    /// Whether anything of the story is written. Asked after every change, so it stops at the first words.
    static func hasWords(_ project: Project) -> Bool {
        project.sections.values.contains { section in
            !Pieces.outsideTheStory.contains(section.header.role) && (section.opening + section.scenes.lazy.flatMap(\.blocks)).contains { $0.length > 0 }
        }
    }

    /// There is nothing to see of it yet.
    var isEmpty: Bool { lines.isEmpty && chapters.allSatisfy { $0.words == 0 } && stops.allSatisfy { $0.title.isEmpty || !$0.isUnwritten } }
    var hasScenes: Bool { stops.contains { !$0.title.isEmpty } }
}
