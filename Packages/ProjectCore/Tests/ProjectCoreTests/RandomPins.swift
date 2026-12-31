import Foundation
import ProjectFile
@testable import ProjectModel

/// The pinboard in a random session.
extension RandomSession {
    mutating func anyPlace() -> PinPlace {
        PinPlace(x: Double(number(-90_000..<90_000)) / 100, y: Double(number(-90_000..<90_000)) / pick([100, 7, 1]))
    }

    mutating func anyContent() throws -> Pin.Content {
        let data = smallPicture(number(0..<6))
        switch number(0..<9) {
        case 0:
            pictures.append(data)
            guard let name = AssetName(data: data, fileExtension: "png") else { throw failure("no name for a picture") }
            return .picture(name, name: ExactString(words()))
        case 1:
            pages.append(data)
            guard let name = AssetName(data: data, fileExtension: "pdf") else { throw failure("no name for a PDF") }
            return .pdf(name, page: number(1..<400), name: chance(50) ? ExactString(words()) : "")
        case 2, 3: return .note(ExactString(words()))
        case 4: return .clipping(ExactString(words()), source: chance(50) ? ExactString(words()) : "")
        case 5: return .link(address: pick(["https://example.com/é", "https://example.com/e\u{301}", ""]), title: ExactString(words()))
        case 6, 7:
            // The name is written down with the pin, whatever is said here.
            guard let owner = anyOwner() else { return .note("") }
            return .card(owner)
        default: return .unknown(pick([["later"], .object(JSONObject(uncheckedMembers: [
            .init(key: "type", value: "recording"), .init(key: "length", value: .number("1.250")),
        ]))]))
        }
    }

    /// Somebody, or a scene or chapter, by any identity that leads there.
    mutating func anyOwner() -> Subject? {
        if chance(60), !project.items.isEmpty { return .item(pick(pick(project.items).allIDs)) }
        let section = anySection()
        return section.scenes.isEmpty || chance(20) ? .section(section.id) : .scene(pick(section.scenes).id)
    }

    /// Everything format 1.3 added.
    mutating func changeBoard() throws {
        let pins = project.board?.pins ?? [], threads = project.board?.threads ?? []
        guard let one = pins.isEmpty ? nil : pick(pins) else { return try pin() }
        let other = pick(pins)
        switch number(0..<16) {
        case 0, 1, 2: try pin()
        case 3:
            note("move pins")
            var places = [one.id: anyPlace()]
            places[other.id] = anyPlace()
            try project.movePins(places)
            guard places.allSatisfy({ project.board?.pin($0)?.at == $1 }) else { throw failure("a pin is somewhere else") }
        case 4:
            note("change pin")
            let content = try anyContent(), size = PinSize(width: Double(number(1..<900)), height: Double(number(1..<900)) / 3)
            try project.updatePin(one.id) { $0.shows = content; $0.size = size }
        case 5 where pins.count > 2, 11 where pins.count > 2:
            note("unpin")
            try project.removePins([one.id])
            if project.board?.pin(one.id) != nil || project.board?.threads.contains(where: { $0.from == one.id || $0.to == one.id }) != false {
                throw failure("a pin or its thread is still there")
            }
        case 6 where one.id != other.id, 12 where one.id != other.id:
            note("tie pins")
            let thread = try project.tiePins(one.id, other.id, label: ExactString(words()), ids: &ids)
            let now = project
            guard try project.tiePins(other.id, one.id, ids: &ids) == thread, project == now else { throw failure("two threads between the same pins") }
        case 7 where !threads.isEmpty, 13 where !threads.isEmpty, 14 where !threads.isEmpty:
            note("untie pins")
            try project.removeThreads([pick(threads).id])
        case 8, 9:
            guard let owner = anyOwner() else { return }
            note("give pin")
            try project.givePin(one.id, to: owner)
            guard project.belongings.pins(of: owner).contains(where: { $0.id == one.id }) else { throw failure("a pin doesn't belong where it was put") }
        case 10, 15:
            guard let owner = project.belongings.owners(of: one).first else { return }
            note("take pin")
            try project.takePin(one.id, from: owner)
            if project.belongings.pins(of: owner).contains(where: { $0.id == one.id }) { throw failure("a pin still belongs there") }
        default:
            note("pins to the front")
            try project.bringPinsToFront([one.id])
            if project.board?.pins.last?.id != one.id { throw failure("a pin is not in front") }
        }
    }

    /// Two pins with a thread that has this name on it, so that a new name finds one.
    mutating func nameThread(_ name: String) throws {
        while project.board?.pins.count ?? 0 < 2 { try pin() }
        let two = (project.board?.pins ?? []).suffix(2).map(\.id)
        let thread = try project.tiePins(two[0], two[1], ids: &ids)
        try project.labelThread(thread, ExactString("\(name), \(words())"))
    }

    private mutating func pin() throws {
        note("pin")
        let content = try anyContent(), owner = chance(40) ? anyOwner() : nil
        let id = project.addPin(
            content, at: anyPlace(), size: chance(70) ? PinSize(width: 220, height: Double(number(1..<400))) : nil,
            belongingTo: owner.map { [$0] } ?? [], ids: &ids
        )
        guard project.board?.pins.last?.id == id, project.board?.pins.last?.shows.isAlike(content) == true else { throw failure("the new pin is not in front") }
    }

    /// Nothing but the author's hand changes the board, and whatever happens to people and scenes, a pin goes on
    /// belonging to whoever is still there.
    func checkBoard(before: Project) throws {
        guard let was = before.board else { return }
        guard let now = project.board else { throw failure("the pinboard is gone") }
        guard let kind = log.last else { return }
        func isStep(_ names: [String]) -> Bool { names.contains { kind.hasPrefix("\($0) ") } }
        // `rename` sees to it that nothing but the name is new.
        if !isStep(["pin", "move pins", "change pin", "unpin", "tie pins", "untie pins", "give pin", "take pin", "pins to the front", "undo", "redo", "rename"]) {
            if was.withoutNames != now.withoutNames { throw failure("something else changed the pinboard") }
        }
        if !isStep(["undo", "redo"]) {
            let old = before.belongings, new = project.belongings
            for pin in now.pins {
                guard case .card(let subject, let name) = pin.shows, new.shown(by: pin) == nil,
                      let last = was.pin(pin.id).flatMap(old.shown) else { continue }
                let called = switch last.form {
                case .item: before.item(ItemID(last.uuid))?.name
                case .section: before.sections[SectionID(last.uuid)]?.header.title
                default: before.sections.values.flatMap(\.scenes).first { $0.id.uuid == last.uuid }?.title
                }
                if name != called { throw failure("the card of \(subject.json) lost its last name") }
            }
        }
        guard isStep(["split scene", "join scene", "move scene", "split section", "join section", "move section", "join items", "nest item"]) else { return }
        let old = before.belongings, new = project.belongings
        for pin in was.pins {
            for owner in old.owners(of: pin) where !new.pins(of: owner).contains(where: { $0.id == pin.id }) {
                throw failure("a pin lost \(owner.json)")
            }
        }
    }
}

extension Pinboard {
    /// Without the names on cards, which go along with whoever they show.
    var withoutNames: Pinboard {
        var board = self
        for index in board.pins.indices { if case .card(let subject, _) = board.pins[index].shows { board.pins[index].shows = .card(subject) } }
        return board
    }

    /// What a new name makes of the board. It goes into the author's own words and only there: a clipping is somebody else's.
    func renamed(_ old: String, to new: String) -> Pinboard {
        func words(_ text: ExactString) -> ExactString { ExactString(text.string.replacingOccurrences(of: old, with: new, options: .literal)) }
        var board = self
        for index in board.pins.indices { if case .note(let text) = board.pins[index].shows { board.pins[index].shows = .note(words(text)) } }
        for index in board.ties.indices where board.ties[index].kind == nil { board.ties[index].label = words(board.ties[index].label) }
        return board
    }
}

extension Pin.Content {
    fileprivate func isAlike(_ other: Pin.Content) -> Bool {
        if case .card(let one, _) = self, case .card(let two, _) = other { return one == two }
        return self == other
    }
}
