import Foundation
import ProjectFile
import ProjectModel
import Testing

@Suite("Kinds and their colours")
struct KindTests {
    @Test("A new project starts with person, place and open question, as ordinary data")
    func startingKinds() throws {
        var ids = IdentityMaker.repeatable()
        let project = Project(id: ids.make())
        #expect(project.kinds.map(\.name) == ["Person", "Place", "Open question"])
        #expect(project.kinds.map(\.color) == [.palette("lavender"), .palette("pistachio"), .palette("butter")])
        #expect(project.kinds.allSatisfy { !$0.icon.name.isEmpty })
        #expect(project.problems() == [])
    }

    @Test("An author's kind wins over every later reading, and is stored with the decisions")
    func authorWins() throws {
        var ids = IdentityMaker.repeatable()
        var project = Project(id: ids.make())
        let item = project.addItem("The Marrow", foundAs: .person, ids: &ids)
        #expect(project.kind(of: .item(item))?.name == "Person")
        #expect(project.kind(of: .item(item), finding: .place)?.name == "Place")

        let ship = project.addKind(name: "Ship", icon: "sailboat", color: .palette("mist"), ids: &ids)
        try project.assignKind(ship, to: .item(item))
        for finding in [.person, .place, .openQuestion, "something-new"] as [Finding] {
            #expect(project.kind(of: .item(item), finding: finding)?.id == ship)
            try project.updateItem(item) { $0.foundAs = finding }
            #expect(project.kind(of: .item(item))?.id == ship)
        }
        let story = String(decoding: ProjectParts.storyPart(project).data, as: UTF8.self)
        let decisions = String(decoding: ProjectParts.decisionsPart(project).data, as: UTF8.self)
        #expect(!story.contains(ship.description))
        #expect(decisions.contains(ship.description))

        project.clearKind(of: .item(item))
        try project.updateItem(item) { $0.foundAs = .place }
        #expect(project.kind(of: .item(item))?.name == "Place")
    }

    @Test("Colour lives on the kind: changing it changes every card, and no card stores one")
    func colourOnKind() throws {
        var project = try Samples.novel()
        let person = try #require(project.kinds.first { $0.name == "Person" }).id
        try project.updateKind(person) { $0.color = .custom(.init(red: 0x12, green: 0xAB, blue: 0xFF)); $0.name = "Cast" }
        let ilse = try #require(project.items.first { $0.name == "Ilse" })
        #expect(project.kind(of: .item(ilse.id))?.color == .custom(.init("#12ABFF")!))
        #expect(project.kind(of: .item(ilse.id))?.name == "Cast")
        #expect(!String(decoding: ProjectParts.storyPart(project).data, as: UTF8.self).contains("color"))
        #expect(try project.throughFiles().project == project)
    }

    @Test("Removing a kind needs a replacement and leaves nothing behind")
    func removeKind() throws {
        var ids = IdentityMaker.repeatable(2)
        var project = try Samples.novel()
        let person = try #require(project.kinds.first { $0.name == "Person" }).id
        let place = try #require(project.kinds.first { $0.name == "Place" }).id
        let clue = try #require(project.kinds.first { $0.name == "Clue" }).id
        let items = project.items
        #expect(throws: EditError.replacementNeeded) { try project.removeKind(clue, replacement: clue) }
        #expect(throws: EditError.noSuchKind) { try project.removeKind(clue, replacement: ids.make()) }

        try project.removeKind(clue, replacement: person)
        try project.removeKind(person, replacement: place)
        #expect(project.items == items)
        #expect(project.kinds.map(\.name) == ["Place", "Open question"])
        #expect(project.items.allSatisfy { project.kind(of: .item($0.id)) != nil })
        // Anything that still names a removed kind, even twice removed, leads to what replaced it.
        #expect(project.kind(clue)?.id == place)
        #expect(project.kind(person)?.id == place)
        // A person found tomorrow has a kind too.
        let late = project.addItem("Ansgar", foundAs: .person, ids: &ids)
        #expect(project.kind(of: .item(late))?.id == place)
        #expect(project.problems() == [])
        #expect(try project.throughFiles().project == project)
    }

    @Test("When two items turn out to be one, an author's kind is not lost")
    func joinedItems() throws {
        var ids = IdentityMaker.repeatable()
        var project = Project(id: ids.make())
        let first = project.addItem("Ilse", foundAs: .person, ids: &ids)
        let second = project.addItem("The figurehead", foundAs: .person, ids: &ids)
        let object = project.addKind(name: "Object", icon: "shippingbox", color: .palette("clay"), ids: &ids)
        try project.assignKind(object, to: .item(second))
        try project.joinItems(first, second)
        #expect(project.kind(of: .item(first))?.id == object)
        #expect(project.kind(of: .item(second))?.id == object)
        project.clearKind(of: .item(first))
        #expect(project.kind(of: .item(first))?.name == "Person")
    }

    @Test("Kinds, icons, colours and subjects from a newer version survive")
    func newerData() throws {
        let project = try Samples.novel()
        var parts = ProjectParts.encode(project)
        guard case .object(var file)? = parts["project.json"], case .array(var kinds)? = file["kinds"] else {
            Issue.record("There are no kinds in the file")
            return
        }
        let newer = """
        {"id": "11111111-2222-4333-8444-555555555555", "name": "Weather", "icon": "cloud.of.the.future",
         "color": {"gradient": ["#000000", "#FFFFFF"], "angle": 1.50}, "sound": {"file": "rain", "volume": 1e2}}
        """
        kinds.append(try JSON(data: Data(newer.utf8)))
        file["kinds"] = .array(kinds)
        parts["project.json"] = .object(file)
        guard case .object(var decisions)? = parts["decisions.json"], case .array(var assignments)? = decisions["kindAssignments"] else {
            Issue.record("There are no assignments in the file")
            return
        }
        let assignment = """
        {"subject": "map-pin:99999999-2222-4333-8444-555555555555",
         "kind": "11111111-2222-4333-8444-555555555555", "since": 2031}
        """
        assignments.append(try JSON(data: Data(assignment.utf8)))
        decisions["kindAssignments"] = .array(assignments)
        parts["decisions.json"] = .object(decisions)

        let (read, notices) = ProjectParts.decode(parts.mapValues { .success($0) }, fallbackID: project.id)
        #expect(notices == [])
        #expect(read.kinds.last?.icon == "cloud.of.the.future")
        let written = ProjectParts.encode(read)
        #expect(written == parts)
        #expect(read.problems() == [])
    }

    @Test("A kind that went missing is put back as a blank one instead of orphaning its cards")
    func missingKind() throws {
        let project = try Samples.novel()
        let clue = try #require(project.kinds.first { $0.name == "Clue" })
        var parts = ProjectParts.encode(project)
        var damaged = project
        damaged.kinds.removeAll { $0.id == clue.id }
        parts["project.json"] = ProjectParts.projectPart(damaged)
        let (read, notices) = ProjectParts.decode(parts.mapValues { .success($0) }, fallbackID: project.id)
        #expect(notices.map(\.kind) == [.missingKind])
        #expect(read.kindAssignments == project.kindAssignments)
        #expect(read.kind(clue.id) != nil)
    }
}
