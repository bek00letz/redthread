import Foundation
import ProjectModel

/// A scene the author worked on, and where in it.
///
/// The project's own history knows only days and chapters, so this is kept on this Mac, beside the caret. On another Mac
/// there is only the history, and `ProjectSession.lastPlaces` says as much as that allows.
public struct WorkedOn: Codable, Hashable, Sendable {
    var section: String
    /// Nil for text outside every scene.
    var scene: String?
    var spot: WritingPlace.Spot
    var day: String

    fileprivate var key: String { scene ?? section }
    fileprivate var date: CalendarDay? { CalendarDay(day) }
    /// More than are ever shown, because scenes can be deleted or joined.
    fileprivate static let kept = 12
}

/// A place to go back to, in the author's own words.
public struct LastPlace: Hashable, Sendable, Identifiable {
    public let id: NoteOwner
    public let name: PlaceName
    /// Where the author stopped.
    public let place: ProjectSession.Place
    /// The sentences that end there.
    public let words: String
    /// What the author has in their head about it.
    public let note: String
}

/// What a scene is called where it is spoken of alone.
public struct PlaceName: Hashable, Sendable {
    public let title: String
    /// The chapter, if the title is not already that.
    public let chapter: String?

    public init(title: String, chapter: String? = nil) {
        self.title = title
        self.chapter = chapter
    }
}

extension Contents {
    /// The same names as in the sidebar.
    public func placeName(of owner: NoteOwner, in project: Project) -> PlaceName {
        guard let id = project.section(of: owner), let section = project.sections[id] else { return PlaceName(title: "") }
        // The row of a scene without a home is named after the scene.
        let chapter = section.header.role == .loose ? item(.section(id))?.title ?? "" : SectionNames.full(name(of: id), id, in: project)
        guard section.looseScene == nil, case .scene(let scene) = owner, let row = item(.scene(scene, in: id)) else {
            return PlaceName(title: chapter)
        }
        return PlaceName(title: row.hasOwnTitle ? row.title : row.name, chapter: chapter)
    }
}

extension ProjectSession {
    // MARK: Writing down what the author has in their head

    /// Changes the note of a scene, or of text outside every scene.
    /// - Parameters:
    ///   - typed: where the edit began and ended in the note, for letters typed one after the other.
    ///   - continues: the edit certainly belongs to the last one, as every step of composing a character does.
    ///   - place: where the author is on the page, which is where Undo leads back to.
    public func setNote(
        _ note: String, of owner: NoteOwner, _ name: String = "Note", typed: (start: Int, end: Int)? = nil, continues: Bool = false,
        isWordEnd: Bool = false, at place: Place?
    ) throws {
        let run = typed.map {
            Run(.jotting(owner), in: project.section(of: owner), from: $0.start, to: $0.end, continues: continues, isWordEnd: isWordEnd)
        }
        try change(name, run: run, at: place, isWriting: false, jotting: owner) { project, _ in
            try project.setNote(ExactString(note), of: owner)
            return place
        }
    }

    // MARK: Remembering

    /// What counts is the same as for the history, and writing a note. docs/APP.md says why.
    func rememberWork(at place: Place?, jotting owner: NoteOwner?) {
        guard let id = owner.flatMap(project.section) ?? place?.section, let section = project.sections[id] else { return }
        let caret = place.flatMap { $0.section == id ? section.location(at: $0.range.lowerBound) : nil }
        let scene: ProjectScene?
        switch owner {
        case .scene(let own): scene = section.scenes.first { $0.id == own }
        case .section: scene = nil
        case nil: scene = section.scenes.first { scene in scene.blocks.contains { $0.id == caret?.block } }
        }
        let blocks = scene?.blocks ?? section.opening
        guard let last = blocks.last else { return }
        var spot = WritingPlace.Spot(block: last.id, offset: last.length)
        if let caret, blocks.contains(where: { $0.id == caret.block }) { spot = .init(block: caret.block, offset: caret.offset) }
        var work = WorkedOn(section: "\(id)", scene: scene.map { "\($0.id)" }, spot: spot, day: clock.today.description)
        // Writing a note is no reason to forget which sentence came last.
        if owner != nil, let earlier = memory.recent.first(where: { $0.key == work.key }) { work.spot = earlier.spot }
        if memory.recent.first == work { return }
        memory.recent = [work] + memory.recent.filter { $0.key != work.key }.prefix(WorkedOn.kept - 1)
    }

    // MARK: Coming back

    /// From so many days on, the author is asked whether they want to see where they were.
    public static let longAbsence = 7

    /// The last day the author wrote in this project, here or on another Mac. Nil if they never did.
    public var lastDay: CalendarDay? { (package.writing.days.suffix(1) + memory.recent.compactMap(\.date)).max() }

    /// The day the author last wrote, if that is a while ago and they didn't send the word about it away.
    public var absence: CalendarDay? {
        lastDay.flatMap { $0.days(until: clock.today) >= Self.longAbsence && memory.absencePutAway != $0.description ? $0 : nil }
    }

    /// Not again until they have written and been away once more.
    public func putAwayAbsence() { memory.absencePutAway = lastDay?.description ?? "" }

    /// The day as people there write it, with the year if it is another one.
    public func words(for day: CalendarDay, locale: Locale = .autoupdatingCurrent) -> String {
        var style = Date.FormatStyle(locale: locale, timeZone: clock.timeZone()).day().month(.wide)
        if day.year != clock.today.year { style = style.year() }
        return day.date(in: clock.timeZone()).formatted(style)
    }

    /// Where a remembered scene is now: itself, the one it was joined to, or nil if it was deleted.
    private func owner(of work: WorkedOn, in written: SectionID?) -> NoteOwner? {
        if let scene = work.scene {
            return switch SceneID(scene).flatMap(project.home) {
            case .scene(let id, _): .scene(id)
            case .opening(let id): .section(id)
            case nil: nil
            }
        }
        // It was text outside every scene, and can have become one since.
        guard let section = written.flatMap({ project.sections[$0] }) else { return nil }
        let holder = section.scenes.first { scene in scene.blocks.contains { "\($0.id)" == work.spot.block } }?.id
        return section.noteOwner(at: holder) ?? section.noteOwner(at: section.scenes.first?.id)
    }

    /// The scenes the author worked on last, newest first. Everything in it is their own text.
    public func lastPlaces(_ most: Int = 3) -> [LastPlace] {
        struct Found {
            let day: CalendarDay, owner: NoteOwner, spot: WritingPlace.Spot?
        }
        let project = self.project, contents = Contents(project)
        var found: [Found] = [], known: [SectionID: CalendarDay] = [:]
        for work in memory.recent {
            guard let day = work.date else { continue }
            let written = SectionID(work.section).flatMap(project.home)
            guard let owner = owner(of: work, in: written) else {
                // Deleted. The history has the chapter, which must not stand in for it.
                if let written { known[written] = max(known[written] ?? day, day) }
                continue
            }
            for id in [written, project.section(of: owner)].compactMap({ $0 }) { known[id] = max(known[id] ?? day, day) }
            found.append(Found(day: day, owner: owner, spot: work.spot))
        }
        // Written on another Mac, or before this one kept count of scenes. Only the chapter is known, so it is the chapter
        // that is named, and the end of its text has to do.
        var chapters: Set<NoteOwner> = []
        let order = Dictionary(uniqueKeysWithValues: project.outline.all.enumerated().map { ($1, $0) })
        let history = package.writing.lastDays.compactMap { old, day in project.home(of: old).map { (id: $0, day: day) } }
            .sorted { (order[$0.id] ?? 0) > (order[$1.id] ?? 0) }
        for (id, day) in history {
            guard let section = project.sections[id], known[id].map({ $0 < day }) ?? true else { continue }
            let last = section.scenes.last { !$0.isUnwritten }?.id
            guard let owner = section.noteOwner(at: last) ?? section.noteOwner(at: section.scenes.first?.id) else { continue }
            known[id] = day
            found.append(Found(day: day, owner: owner, spot: nil))
            chapters.insert(owner)
        }
        var places: [LastPlace] = [], used: Set<NoteOwner> = []
        // Those of one day stay in the order they were worked on.
        for item in found.enumerated().sorted(by: { ($1.element.day, $0.offset) < ($0.element.day, $1.offset) }).map(\.element) {
            guard places.count < most, used.insert(item.owner).inserted, let id = project.section(of: item.owner),
                  let section = project.sections[id] else { continue }
            var blocks = section.opening
            if case .scene(let scene) = item.owner { blocks = section.scenes.first { $0.id == scene }?.blocks ?? [] }
            let stop = LastWords(in: blocks, at: item.spot)
            let note = project.note(of: item.owner)?.string.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if stop.words.isEmpty, note.isEmpty { continue }
            let position = section.position(of: stop.spot) ?? 0
            let name = item.spot == nil && chapters.contains(item.owner)
                ? contents.placeName(of: item.owner, in: project).chapter.map { PlaceName(title: $0) } : nil
            places.append(LastPlace(
                id: item.owner, name: name ?? contents.placeName(of: item.owner, in: project),
                place: Place(section: id, range: position..<position), words: stop.words, note: note
            ))
        }
        return places
    }
}

/// The sentences somebody wrote last, up to where they stopped.
struct LastWords {
    private(set) var words = ""
    private(set) var spot: WritingPlace.Spot

    /// Enough to be back in it, and little enough to be read at a glance.
    private static let sentences = 2, few = 60, most = 280

    init(in blocks: [TextBlock], at stopped: WritingPlace.Spot?) {
        let written = blocks.last { $0.length > 0 } ?? blocks.last
        spot = WritingPlace.Spot(block: written?.id ?? BlockID(UUID()), offset: written?.length ?? 0)
        if let stopped, let block = blocks.first(where: { "\($0.id)" == stopped.block }) {
            spot = WritingPlace.Spot(block: block.id, offset: min(max(stopped.offset, 0), block.length))
        }
        guard let index = blocks.firstIndex(where: { "\($0.id)" == spot.block }) else { return }
        var lines: [String] = [], count = 0, end = spot.offset
        for block in blocks[...index].reversed() {
            var part = Self.sentences(of: block.plainText, before: end)
            end = .max
            if part.isEmpty { continue }
            let room = max(1, Self.sentences - count)
            part = part.suffix(room)
            count += part.count
            lines.insert(part.joined().trimmingCharacters(in: .whitespacesAndNewlines), at: 0)
            // One short line of a conversation says little by itself.
            if lines.reduce(0, { $0 + $1.count }) >= Self.few || count > Self.sentences { break }
        }
        words = Self.shortened(lines.joined(separator: "\n"))
    }

    /// The sentences that begin before a position. The one it is in is there as a whole.
    private static func sentences(of text: String, before end: Int) -> [String] {
        var found: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { _, _, range, stop in
            if !found.isEmpty, range.lowerBound.utf16Offset(in: text) >= end { return stop = true }
            // A footnote or a picture is no word.
            let sentence = text[range].filter { $0 != "\u{FFFC}" }
            if !sentence.allSatisfy(\.isWhitespace) { found.append(sentence) }
        }
        return found
    }

    /// The end is where they stopped, so what is too much goes from the beginning.
    private static func shortened(_ text: String) -> String {
        guard text.count > most else { return text }
        let end = text.suffix(most)
        return "…" + (end.firstIndex(where: \.isWhitespace).map { end[$0...].drop(while: \.isWhitespace) } ?? end)
    }
}
