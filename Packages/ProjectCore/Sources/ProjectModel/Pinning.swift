import Foundation

// Everything that can be done with the pinboard. Each call is one change, however many pins it touches.

extension Project {
    /// Puts something on the board, in front of everything else.
    @discardableResult
    public mutating func addPin(
        _ content: Pin.Content, at place: PinPlace, size: PinSize? = nil, belongingTo subjects: [Subject] = [],
        ids: inout IdentityMaker
    ) -> PinID {
        var pin = Pin(id: ids.make(), at: place, size: size, shows: content)
        for subject in subjects where !pin.subjects.contains(subject) { pin.owners.append(.subject(subject)) }
        change { $0.pins.append(pin) }
        return pin.id
    }

    /// Changes what a pin shows, or where and how large it is.
    public mutating func updatePin(_ id: PinID, _ change: (inout Pin) -> Void) throws {
        guard let index = board?.pins.firstIndex(where: { $0.id == id }) else { throw EditError.noSuchPin }
        self.change { board in
            change(&board.pins[index])
            board.pins[index].id = id
        }
    }

    /// Moves pins together. All of them, or none.
    public mutating func movePins(_ places: [PinID: PinPlace]) throws {
        let known = Set(board?.pins.map(\.id) ?? [])
        guard known.isSuperset(of: places.keys) else { throw EditError.noSuchPin }
        change { board in
            for index in board.pins.indices {
                guard var place = places[board.pins[index].id] else { continue }
                place.extras = board.pins[index].at.extras
                board.pins[index].at = place
            }
        }
    }

    /// Brings pins in front of all others. They keep their order among each other.
    public mutating func bringPinsToFront(_ ids: Set<PinID>) throws {
        guard let board, ids.allSatisfy({ board.pin($0) != nil }) else { throw EditError.noSuchPin }
        change { $0.pins = $0.pins.filter { !ids.contains($0.id) } + $0.pins.filter { ids.contains($0.id) } }
    }

    /// Takes pins off the board, with the threads that were tied to them.
    public mutating func removePins(_ ids: Set<PinID>) throws {
        guard let board, ids.allSatisfy({ board.pin($0) != nil }) else { throw EditError.noSuchPin }
        change { board in
            board.pins.removeAll { ids.contains($0.id) }
            board.ties.removeAll { ids.contains($0.from) || ids.contains($0.to) }
        }
    }

    /// Ties a thread. Between two pins there is only one, whichever way it was drawn.
    /// - Returns: the thread that is there now.
    @discardableResult
    public mutating func tiePins(_ from: PinID, _ to: PinID, label: ExactString = "", ids: inout IdentityMaker) throws -> PinThreadID {
        guard let board, board.pin(from) != nil, board.pin(to) != nil, from != to else { throw EditError.noSuchPin }
        if let there = board.threads.first(where: { $0.ties(from, to) }) { return there.id }
        let thread = PinThread(id: ids.make(), from: from, to: to, label: label)
        change { $0.ties.append(thread) }
        return thread.id
    }

    public mutating func labelThread(_ id: PinThreadID, _ label: ExactString) throws {
        guard let index = board?.ties.firstIndex(where: { $0.id == id && $0.kind == nil }) else { throw EditError.noSuchThread }
        change { $0.ties[index].label = label }
    }

    public mutating func removeThreads(_ ids: Set<PinThreadID>) throws {
        guard ids.isSubset(of: Set(board?.threads.map(\.id) ?? [])) else { throw EditError.noSuchThread }
        change { $0.ties.removeAll { ids.contains($0.id) } }
    }

    /// The board is there from the first pin on, and stays when the last one goes. An empty board and none are different:
    /// a version without a board says nothing about the pins of today (`goBack`).
    private mutating func change(_ change: (inout Pinboard) -> Void) {
        var new = board ?? Pinboard()
        change(&new)
        board = new
        // While somebody is in the book, their card needs no name. It is written down all the same whenever the board changes,
        // because another program may take them out without knowing of the board.
        writeNames(of: Set(new.pins.compactMap(\.shows.subject)), from: self)
    }

    /// Whoever was in the book before a change and is gone now leaves the last name on their card. `ProjectSession.change`
    /// asks for it, so it holds however they went.
    package mutating func keepNamesOfGone(since before: Project) {
        let shown = Set(board?.pins.compactMap(\.shows.subject) ?? [])
        if shown.isEmpty { return }
        let home = belongings.home
        writeNames(of: shown.filter { home[$0] == nil }, from: before)
    }

    private mutating func writeNames(of subjects: Set<Subject>, from project: Project) {
        guard !subjects.isEmpty, var board else { return }
        // Its board may not have the cards that ask, so it is asked with this one.
        var there = project
        there.board = board
        let home = there.belongings.home
        for index in board.pins.indices {
            guard case .card(let subject, let old) = board.pins[index].shows, subjects.contains(subject),
                  let name = home[subject].flatMap(project.name), name != old else { continue }
            board.pins[index].shows = .card(subject, name: name)
        }
        if board != self.board { self.board = board }
    }

    private func name(of subject: Subject) -> ExactString? {
        switch subject.form {
        case .item: item(ItemID(subject.uuid))?.name
        case .section: sections[SectionID(subject.uuid)]?.header.title
        case .scene: sections.values.lazy.flatMap(\.scenes).first { $0.id.uuid == subject.uuid }?.title
        default: nil
        }
    }

    /// Another state of this project takes the place of `current`, such as with Undo. If that is from before the first
    /// pin, its board is empty and not away.
    package mutating func keepBoardPlace(of current: Project) {
        if board == nil, current.board != nil { board = Pinboard() }
    }
}

// MARK: - Who a pin belongs to, and whose card it is

/// Whom every pin belongs to and whose card it is, as the project is now. It looks through all scenes once, so whoever asks for many pins
/// keeps it until the project changes.
public struct Belongings: Sendable {
    fileprivate var home: [Subject: Subject] = [:]
    private let pins: [Pin]

    init(_ project: Project) {
        pins = project.board?.pins ?? []
        if pins.allSatisfy({ $0.owners.isEmpty && $0.shows.subject == nil }) { return }
        for item in project.items { for id in item.allIDs { home[.item(id)] = .item(item.id) } }
        for section in project.sections.values {
            home[.section(section.id)] = .section(section.id)
            for record in section.header.absorbedSections { home[.section(record.id)] = .section(section.id) }
            // Joined to what comes before the first scene, so it is in no scene any more.
            for record in section.header.absorbedScenes { home[.scene(record.id)] = .section(section.id) }
            for scene in section.scenes {
                for record in scene.header.allRecords { home[.scene(record.id)] = .scene(scene.id) }
            }
        }
    }

    /// Who the pin belongs to now, in the order the author said it. Two who were joined are one. Whoever is gone from the
    /// book is not among them, and is again if they come back.
    public func owners(of pin: Pin) -> [Subject] {
        var found: [Subject] = []
        for subject in pin.subjects { if let now = home[subject], !found.contains(now) { found.append(now) } }
        return found
    }

    /// Whose card the pin is. Nil if it is no card, or if its own is gone from the book: then its last name is all there is.
    public func shown(by pin: Pin) -> Subject? { pin.shows.subject.flatMap { home[$0] } }

    /// What belongs to somebody, from the back of the board to the front.
    public func pins(of subject: Subject) -> [Pin] {
        guard let subject = home[subject] else { return [] }
        return pins.filter { owners(of: $0).contains(subject) }
    }

    fileprivate func isSame(_ one: Subject, _ other: Subject) -> Bool { one == other || home[one].map { $0 == home[other] } ?? false }
}

extension Project {
    public var belongings: Belongings { Belongings(self) }

    /// The pin belongs to a person, a place, a scene or a chapter, besides whom it belongs to already.
    public mutating func givePin(_ id: PinID, to subject: Subject) throws {
        guard let pin = board?.pin(id) else { throw EditError.noSuchPin }
        guard isHere(subject) else { throw EditError.noSuchOwner }
        let belongings = belongings
        if pin.subjects.contains(where: { belongings.isSame($0, subject) }) { return }
        try updatePin(id) { $0.owners.append(.subject(subject)) }
    }

    /// It no longer belongs there. Somebody who was joined to them is the same to the author, so that goes as well.
    public mutating func takePin(_ id: PinID, from subject: Subject) throws {
        guard board?.pin(id) != nil else { throw EditError.noSuchPin }
        let belongings = belongings
        try updatePin(id) { pin in
            pin.owners.removeAll { if case .subject(let owner) = $0 { belongings.isSame(owner, subject) } else { false } }
        }
    }

    private func isHere(_ subject: Subject) -> Bool {
        switch subject.form {
        case .item: item(ItemID(subject.uuid)) != nil
        case .scene: home(of: SceneID(subject.uuid)) != nil
        case .section: home(of: SectionID(subject.uuid)) != nil
        default: false
        }
    }
}
