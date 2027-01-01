import CoreGraphics
import Foundation
import ProjectModel
import StoryFacts
import StoryReading
import Testing
@testable import BoardSurface
@testable import PeopleBoard

/// Where people stand and how the lines between them go, for families of every kind.
@Suite struct LayoutTests {
    private typealias Link = PeopleLayout.Link
    static func person(_ number: Int, _ relative: String? = nil) -> OnBoard {
        OnBoard(ItemID(UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, UInt8(number / 256), UInt8(number % 256)))), relative)
    }
    private static func link(_ one: Int, _ relation: Relation, _ two: Int) -> Link { Link(one: person(one), two: person(two), relation: relation) }
    private static func parents(_ one: Int, _ two: Int, of children: ClosedRange<Int>) -> [Link] { children.flatMap { [link(one, .parent, $0), link(two, .parent, $0)] } }

    private static func lines(_ links: [Link]) -> [PeopleCast.Line] {
        links.map { PeopleCast.Line(one: $0.one, two: $0.two, relation: $0.relation, ties: [], label: $0.relation.name.string, sentences: ["So it is"]) }
    }

    private static func frame(_ place: CGPoint) -> CGRect { CGRect(origin: place, size: PeopleLayout.size) }

    private static func overlaps(_ places: [OnBoard: CGPoint]) -> Int {
        let all = places.values.map(frame)
        return all.indices.reduce(0) { sum, one in sum + all[(one + 1)...].count { $0.intersects(all[one]) } }
    }

    /// Lines that go through somebody they have nothing to do with.
    private static func crossings(_ links: [Link], _ places: [OnBoard: CGPoint]) -> [String] {
        let lines = PeopleLines(lines(links), places), things = places.map { (id: PeopleLines.id($0.key), frame: frame($0.value)) }
        let plan = Plan(things: things, threads: lines.threads)
        return zip(lines.threads, plan.routes).flatMap { thread, route -> [String] in
            guard let route else { return ["\(thread.id) leads nowhere"] }
            let own = Set(thread.from.things + thread.to.things)
            return things.filter { !own.contains($0.id) && route.crosses($0.frame.insetBy(dx: 1, dy: 1)) }.map { "\(thread.id) through \($0.id)" }
        }
    }

    // Everybody has 0 as the oldest.
    private static let families: [(name: String, count: Int, links: [Link])] = [
        ("a couple with three children", 5, [link(0, .married, 1)] + parents(0, 1, of: 2...4)),
        ("one parent", 4, [link(0, .parent, 1), link(0, .parent, 2), link(1, .parent, 3)]),
        ("not married", 3, parents(0, 1, of: 2...2)),
        ("three families", 10, [link(0, .married, 1), link(0, .married, 2), link(0, .married, 3)] + parents(0, 1, of: 4...6) + parents(0, 2, of: 7...8) + parents(0, 3, of: 9...9)),
        ("four generations", 12, [link(0, .married, 1), link(2, .married, 3), link(5, .married, 6), link(4, .married, 9)]
            + parents(0, 1, of: 2...2) + parents(0, 1, of: 4...4) + parents(2, 3, of: 5...5) + parents(5, 6, of: 7...8) + parents(4, 9, of: 10...11)),
        ("sisters", 3, [link(0, .siblings, 1), link(1, .siblings, 2), link(0, .siblings, 2)]),
        ("a sister with a family", 5, [link(0, .siblings, 1), link(1, .married, 2)] + parents(1, 2, of: 3...4)),
        ("seven brothers", 7, (1...6).map { link(0, .siblings, $0) }),
    ]

    @Test(arguments: families.indices) func aFamilyIsClear(_ index: Int) {
        let family = Self.families[index], people = (0..<family.count).map { Self.person($0) }, places = PeopleLayout(people, family.links).places
        #expect(places.count == family.count, "\(family.name)")
        #expect(Self.overlaps(places) == 0, "\(family.name)")
        #expect(Self.crossings(family.links, places) == [], "\(family.name)")
        for link in family.links where link.relation == .parent { #expect(places[link.two]!.y > places[link.one]!.y, "\(family.name): children stand below") }
    }

    /// Whatever contradicts itself has a place for everybody too.
    @Test(arguments: [
        [link(0, .parent, 1), link(1, .parent, 0)], [link(0, .parent, 1), link(1, .parent, 2), link(2, .parent, 0)],
        [link(0, .parent, 3), link(1, .parent, 3), link(2, .parent, 3)], [link(0, .married, 1), link(0, .parent, 1)], [link(0, .parent, 0), link(0, .siblings, 1)],
    ]) private func aContradictionHasAPlace(_ links: [Link]) {
        let people = Array(Set(links.flatMap { [$0.one, $0.two] })), places = PeopleLayout(people, links).places
        #expect(places.count == people.count && Self.overlaps(places) == 0)
        #expect(!PeopleLines(Self.lines(links.filter { $0.one != $0.two }), places).threads.isEmpty)
    }

    /// Whoever has a tie stands together, and strangers apart, in the order they came.
    @Test func strangersStandApart() {
        for (count, links) in [(300, [Self.link(4, .married, 9), Self.link(20, .friends, 4)]), (60, Self.families[4].links), (5, []), (1, [])] {
            let people = (0..<count).map { Self.person($0) }, layout = PeopleLayout(people, links)
            #expect(layout.places.count == count && Self.overlaps(layout.places) == 0)
            let tied = Set(links.flatMap { [$0.one, $0.two] })
            #expect(Set(layout.groups.joined()) == tied && layout.alone == people.filter { !tied.contains($0) })
            let above = tied.map { layout.places[$0]!.y + PeopleLayout.size.height }.max() ?? -.infinity
            #expect(layout.alone.allSatisfy { layout.places[$0]!.y > above })
            let first = layout.alone.map { layout.places[$0]! }
            #expect(zip(first, first.dropFirst()).allSatisfy { ($0.y, $0.x) < ($1.y, $1.x) })
            let all = layout.places.values.map(Self.frame).reduce(CGRect.null) { $0.union($1) }
            #expect(count < 60 || (0.6...3).contains(all.width / all.height), "\(count): \(all.size)")
        }
    }

    /// Books of every kind: nobody covers anybody, everybody has a place, and it is the same each time.
    @Test func anyBookHasRoomForEverybody() {
        var dice = SystemRandomNumberGenerator()
        for _ in 0..<150 {
            let count = Int.random(in: 1...70, using: &dice), relations: [Relation] = [.parent, .married, .siblings, .family, .friends, .worksFor, .enemies]
            let links = (0..<Int.random(in: 0...50, using: &dice)).map { _ in
                Self.link(Int.random(in: 0..<count, using: &dice), relations.randomElement()!, Int.random(in: 0..<count, using: &dice))
            }.filter { $0.one != $0.two }
            let people = (0..<count).map { Self.person($0) }, places = PeopleLayout(people, links).places
            #expect(places.count == count && Self.overlaps(places) == 0, "\(links)")
            #expect(PeopleLayout(people, links).places == places)
        }
    }

    // MARK: Places

    /// Whoever is new finds a place, and nobody else moves, however many times.
    @Test func newcomersMoveNobody() {
        var dice = SystemRandomNumberGenerator()
        for _ in 0..<60 {
            let all = (0..<40).map { Self.person($0) }, relations: [Relation] = [.parent, .married, .siblings, .friends]
            let links = (0..<25).map { _ in Self.link(Int.random(in: 0..<40, using: &dice), relations.randomElement()!, Int.random(in: 0..<40, using: &dice)) }.filter { $0.one != $0.two }
            let put = [all[3]: CGPoint(x: 400, y: 90)]
            var here = Array(all.prefix(8)), before: [OnBoard: CGPoint] = [:], strangers: Set<OnBoard> = []
            while true {
                let known = links.filter { here.contains($0.one) && here.contains($0.two) }, tied = Set(known.flatMap { [$0.one, $0.two] })
                let now = PeoplePlaces(here, known, put: put, before: before, strangers: strangers)
                #expect(now.places.count == here.count && Self.overlaps(now.places) == 0 && now.places[all[3]] == put[all[3]])
                // Only whoever had to do with nobody until now goes to their own.
                for (id, place) in before where !(strangers.contains(id) && tied.contains(id)) { #expect(now.places[id] == place) }
                #expect(now.strangers.isDisjoint(with: tied))
                (before, strangers) = (now.places, now.strangers)
                if here.count == all.count { break }
                here = Array(all.prefix(here.count + 8)).shuffled()
            }
        }
    }

    @Test func aNewChildStandsWithItsFamily() throws {
        let links = Self.families[0].links, people = (0..<5).map { Self.person($0) } + (10..<40).map { Self.person($0) }
        func has(_ link: Link) -> Bool { link.two != Self.person(4) }
        let before = PeoplePlaces(people.filter { $0 != Self.person(4) }, links.filter(has), put: [:], before: [:]).places
        let after = PeoplePlaces(people, links, put: [:], before: before).places, child = try #require(after[Self.person(4)]), other = try #require(after[Self.person(3)])
        #expect(abs(child.x - other.x) < 250 && abs(child.y - other.y) < 250, "\(child) and \(other)")
    }

    /// Sixty strangers, and then the book says that two of them are married, and later who their child is.
    @Test func strangersWhoFindEachOtherStandTogether() {
        let people = (0..<60).map { Self.person($0) }, first = PeoplePlaces(people, [], put: [:], before: [:])
        #expect(first.strangers.count == 60)
        let wed = [Self.link(8, .married, 41)], second = PeoplePlaces(people, wed, put: [:], before: first.places, strangers: first.strangers)
        let family = wed + Self.parents(8, 41, of: 30...30), third = PeoplePlaces(people, family, put: [:], before: second.places, strangers: second.strangers)
        #expect(Self.crossings(wed, second.places) == [] && Self.crossings(family, third.places) == [])
        #expect(people.filter { first.places[$0] != second.places[$0] } == [people[8], people[41]])
        #expect(people.filter { third.places[$0] != second.places[$0] } == [people[30]])
        // Without the tie they stay where they are now.
        #expect(PeoplePlaces(people, wed, put: [:], before: third.places, strangers: third.strangers).places == third.places)
    }

    // MARK: Lines

    @Test func parentsAreALineTheirChildrenHangFrom() throws {
        let links = Self.families[0].links, places = PeopleLayout((0..<5).map { Self.person($0) }, links).places
        let lines = PeopleLines(Self.lines(links + [Self.link(2, .siblings, 3)]), places)
        #expect(lines.threads.count == 4, "One between them, one to each child, and none that says again who is a brother")
        #expect(lines.threads.count { if case .knot = $0.from { true } else { false } } == 3)
        #expect(lines.lines.values.filter { $0.count == 2 }.count == 3, "A child's line is about both")
        #expect(lines.threads.allSatisfy { $0.style == .family && lines.lines[$0.id] != nil })
        #expect(Set(lines.threads.map(\.id)).count == 4)
    }

    /// However somebody is moved, every line still leads from one to the other.
    @Test func linesFollowWhoeverIsMoved() {
        let links = Self.families[3].links, places = PeopleLayout((0..<10).map { Self.person($0) }, links).places
        for id in places.keys {
            for way in [CGVector(dx: -700, dy: 0), CGVector(dx: 700, dy: 0), CGVector(dx: 0, dy: -700), CGVector(dx: 30, dy: 900)] {
                var moved = places
                moved[id] = CGPoint(x: places[id]!.x + way.dx, y: places[id]!.y + way.dy)
                let lines = PeopleLines(Self.lines(links), moved)
                let plan = Plan(things: moved.map { (PeopleLines.id($0.key), Self.frame($0.value)) }, threads: lines.threads)
                #expect(lines.threads.count == 9 && plan.routes.allSatisfy { $0 != nil })
            }
        }
    }
}
