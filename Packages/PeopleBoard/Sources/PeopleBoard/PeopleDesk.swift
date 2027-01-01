import BoardSurface
import CoreGraphics
import Foundation
import ProjectModel
import ProjectSession
import StoryReading

/// What the board of people shows, and what the author does to it. The reading says who there is and what they are to each other,
/// the book has where the author put somebody, and this Mac remembers where everybody else stood.
@MainActor
public final class PeopleDesk {
    public let reader: BookReader
    public let session: ProjectSession
    /// What a section is called in the sidebar.
    public var chapter: (SectionID) -> String = { _ in "" }

    private(set) var cast = PeopleCast.nobody
    private(set) var places: [OnBoard: CGPoint] = [:]
    /// Where everybody stood whom the author didn't move, by who they are now. Somebody they did move goes back there with Undo.
    private var stood: [OnBoard: CGPoint] = [:]
    /// Those of them who had to do with nobody.
    private var strangers: Set<OnBoard> = []

    public init(_ session: ProjectSession, _ reader: BookReader) {
        (self.session, self.reader) = (session, reader)
        stood = Dictionary(session.memory.stood.map { (OnBoard(ItemID($0.person), $0.relative), CGPoint(x: $0.x, y: $0.y)) }, uniquingKeysWith: { $1 })
        strangers = Set(session.memory.stood.filter(\.isStranger).map { OnBoard(ItemID($0.person), $0.relative) })
        reader.observe(self) { [weak self] in if $0 == .reading { self?.followNames() } }
        followNames()
    }

    /// Whether there is anybody to show.
    public var hasSomebody: Bool { PeopleCast.hasSomebody(reader.reading) }

    /// Works out who is there and where they stand.
    func update() {
        guard let reading = reader.reading else { return }
        cast = PeopleCast(reading, in: session.project, chapter: chapter)
        let put = reader.places(on: .people).mapValues { CGPoint(x: $0.x, y: $0.y) }
        let now = PeoplePlaces(cast.people.map(\.id), cast.lines.map(\.link), put: put, before: stood, strangers: strangers)
        (places, strangers) = (now.places, now.strangers)
        // Whoever comes while the author looks finds a place, and nobody else moves.
        for (id, place) in places where put[id] == nil { stood[id] = place }
    }

    /// Keeps where everybody stood for the next time. As long as the book is being read for the first time, that would only be
    /// where chance put them, so the next time the board draws itself anew.
    func remember() {
        guard reader.isAtRest || !session.memory.stood.isEmpty else { return (stood, strangers) = ([:], []) }
        keep()
    }

    private func keep() {
        guard let reading = reader.reading else { return }
        let new = stood.compactMap { id, place in
            reading.entity(id.person).map { StoodAt(person: id.person.uuid, name: $0.label, relative: id.relative, x: place.x, y: place.y, isStranger: strangers.contains(id)) }
        }.sorted { ($0.person.uuidString, $0.relative ?? "") < ($1.person.uuidString, $1.relative ?? "") }
        if new != session.memory.stood { session.memory.stood = new }
    }

    /// Somebody the book doesn't have yet has another identity once they have another name. So their name goes along, also while
    /// the board is closed.
    private func followNames() {
        guard !session.memory.stood.isEmpty, let reading = reader.reading else { return }
        let labels = Dictionary(reading.record.entities.map { ($0.id.uuid, $0.label) }, uniquingKeysWith: { first, _ in first })
        guard session.memory.stood.contains(where: { labels[$0.person] != $0.name }) else { return }
        session.memory.stood = session.memory.stood.map { one in
            var one = one
            // Somebody who isn't in the book just now may come back with Undo.
            guard let now = reading.found(reading.current(ItemID(one.person)), called: one.name), now.uuid != one.person || labels[one.person] != nil else { return one }
            if now.uuid != one.person {
                let old = OnBoard(ItemID(one.person), one.relative), new = OnBoard(now, one.relative)
                if strangers.remove(old) != nil { strangers.insert(new) }
                if let place = stood.removeValue(forKey: old), stood[new] == nil { stood[new] = place }
            }
            (one.person, one.name) = (now.uuid, labels[now.uuid] ?? one.name)
            return one
        }
    }

    // MARK: What the author does

    func move(_ people: [OnBoard], by: CGVector) throws {
        try reader.put(Dictionary(people.compactMap { id in places[id].map { (id, PinPlace(x: $0.x + by.dx, y: $0.y + by.dy)) } }, uniquingKeysWith: { $1 }), on: .people)
    }

    /// Everybody as if nobody had ever been moved.
    func putInOrder() throws {
        (stood, strangers) = ([:], [])
        session.memory.stood = []
        try reader.forgetPlaces(on: .people)
    }
}
