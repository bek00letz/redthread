import BoardSurface
import CoreGraphics
import StoryReading

/// Where everybody stands: where the author put them, where they stood before, and for whoever is new, somewhere near those
/// they have to do with. Nobody is moved to make room for somebody else. Only whoever stood among the strangers leaves them as
/// soon as the book says what they are to somebody. Otherwise the lines would run through all the others.
struct PeoplePlaces {
    private(set) var places: [OnBoard: CGPoint] = [:]
    /// Those who were given a place because they had to do with nobody.
    private(set) var strangers: Set<OnBoard> = []

    /// - Parameters:
    ///   - people: who appears most often first.
    ///   - put: where the author put them.
    ///   - before: where the others stood when the author last looked. Empty if they never did, or asked for order.
    ///   - strangers: those of them who had to do with nobody.
    init(_ people: [OnBoard], _ links: [PeopleLayout.Link], put: [OnBoard: CGPoint], before: [OnBoard: CGPoint], strangers old: Set<OnBoard> = []) {
        let layout = PeopleLayout(people, links), here = Set(people), size = PeopleLayout.size, alone = Set(layout.alone)
        places = before.filter { here.contains($0.key) && !(old.contains($0.key) && !alone.contains($0.key)) }
            .merging(put.filter { here.contains($0.key) }) { $1 }
        strangers = old.intersection(alone).union(before.isEmpty ? alone : alone.filter { places[$0] == nil })
        func frames() -> [CGRect] { places.values.map { CGRect(origin: $0, size: size) } }
        func free(_ wanted: CGPoint) -> CGPoint {
            FreeSpot.corner(for: size, near: CGPoint(x: wanted.x + size.width / 2, y: wanted.y + size.height / 2), among: frames())
        }
        if before.isEmpty {
            // The whole of it as it would be, around those the author has moved.
            let theirs = frames()
            var late: [(OnBoard, CGPoint)] = []
            for id in people where places[id] == nil {
                guard let place = layout.places[id] else { continue }
                if theirs.contains(where: { $0.intersects(CGRect(origin: place, size: size)) }) { late.append((id, place)) } else { places[id] = place }
            }
            for (id, place) in late { places[id] = free(place) }
            return
        }

        var near: [OnBoard: [(id: OnBoard, isFamily: Bool)]] = [:]
        for link in links {
            near[link.one, default: []].append((link.two, link.relation.isFamily))
            near[link.two, default: []].append((link.one, link.relation.isFamily))
        }
        for group in layout.groups {
            var new = group.filter { places[$0] == nil }
            guard !new.isEmpty else { continue }
            if new.count == group.count {
                // Nobody of theirs is here yet. They stand together, above everything else, so that the strangers stay last.
                let own = group.compactMap { layout.places[$0] }, left = own.map(\.x).min()!, top = own.map(\.y).min()!
                let room = CGSize(width: own.map(\.x).max()! - left + size.width, height: own.map(\.y).max()! - top + size.height)
                let corner = above(room)
                for id in group { if let place = layout.places[id] { places[id] = CGPoint(x: corner.x + place.x - left, y: corner.y + place.y - top) } }
                continue
            }
            // Each beside somebody of theirs who is here, as far away as if all of them were new.
            while !new.isEmpty {
                let next = new.first { id in near[id]?.contains { places[$0.id] != nil } == true } ?? new[0]
                let known = (near[next] ?? []).filter { places[$0.id] != nil }, one = (known.first(where: \.isFamily) ?? known.first)?.id
                if let one, let from = places[one], let home = layout.places[next], let theirs = layout.places[one] {
                    places[next] = free(CGPoint(x: from.x + home.x - theirs.x, y: from.y + home.y - theirs.y))
                } else {
                    places[next] = above(size)
                }
                new.removeAll { $0 == next }
            }
        }

        let new = layout.alone.filter { places[$0] == nil }
        guard !new.isEmpty else { return }
        // Those without a tie go on where the others of them stand.
        let old = layout.alone.filter { put[$0] == nil && strangers.contains($0) }.compactMap { places[$0] }
        let start = old.isEmpty ? below : CGPoint(x: old.map(\.x).min()!, y: old.map(\.y).min()!)
        let width = old.map { Int((($0.x - start.x) / (size.width + PeopleLayout.close)).rounded()) + 1 }.max() ?? PeopleLayout.columns(new.count)
        var cell = 0
        for id in new {
            while true {
                let place = PeopleLayout.cell(cell, max(width, min(new.count + old.count, 5)), from: start)
                cell += 1
                let room = CGRect(origin: place, size: size).insetBy(dx: -FreeSpot.gap, dy: -FreeSpot.gap)
                if !places.values.contains(where: { room.intersects(CGRect(origin: $0, size: size)) }) { places[id] = place; break }
            }
        }
    }

    /// With room for one more row below, because whoever comes next is often their child.
    private func above(_ room: CGSize) -> CGPoint {
        guard let left = places.values.map(\.x).min(), let top = places.values.map(\.y).min() else { return .zero }
        return CGPoint(x: left, y: top - PeopleLayout.apart - PeopleLayout.size.height - PeopleLayout.down - room.height)
    }

    private var below: CGPoint {
        guard let left = places.values.map(\.x).min(), let bottom = places.values.map(\.y).max() else { return .zero }
        return CGPoint(x: left, y: bottom + PeopleLayout.size.height + PeopleLayout.apart)
    }
}
