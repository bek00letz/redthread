import Foundation
import ProjectModel
import ProjectSession
import StoryMemory

// What the author does with the people of the book on a board that draws itself: where they put somebody, and who has died.
// Both are decisions, like everything the author says about somebody. So they follow a new name and two who become one, are
// undone, are in every version, and are carried along by a build that knows nothing of them.

/// Somebody on such a board: a person, or somebody the book only speaks of as "her mother".
public struct OnBoard: Hashable, Sendable {
    /// For somebody without a name, whose mother it is.
    public var person: ItemID
    /// "mother". Nil for the person themselves.
    public var relative: String?

    public init(_ person: ItemID, _ relative: String? = nil) { (self.person, self.relative) = (person, relative) }
}

/// A board that is drawn from the book.
public enum StoryBoard: String, Sendable { case people }

/// "people 120.5 64", and for an open place "people 120.5 64 mother".
struct Spot: Equatable {
    var board: String, at: PinPlace, relative: String?

    init(_ board: StoryBoard, _ at: PinPlace, _ relative: String?) { (self.board, self.at, self.relative) = (board.rawValue, at, relative) }

    init?(_ text: String) {
        let parts = text.split(separator: " ", maxSplits: 3).map(String.init)
        guard parts.count > 2, let x = Double(parts[1]), let y = Double(parts[2]), x.isFinite, y.isFinite else { return nil }
        (board, at, relative) = (parts[0], PinPlace(x: x, y: y), parts.count > 3 ? parts[3] : nil)
    }

    var text: String {
        func plain(_ value: Double) -> String { value == value.rounded() ? "\(Int(value))" : "\(value)" }
        return ([board, plain(at.x), plain(at.y)] + [relative].compactMap(\.self)).joined(separator: " ")
    }
}

extension Decision {
    /// Whether it says the same sort of thing about the same subject, so only one of the two can hold.
    func isInstead(of other: Decision) -> Bool {
        guard kind == other.kind else { return false }
        switch kind {
        case .died: return true
        case .standsAt:
            guard let one = Spot(answer.string), let two = Spot(other.answer.string) else { return false }
            return one.board == two.board && one.relative == two.relative
        default: return false
        }
    }
}

extension BookReader {
    private func decisions(_ kind: Decision.Kind) -> [(decision: Decision, who: ItemID)] {
        guard let record = reading?.record else { return [] }
        let project = session.project
        return project.decisions.compactMap { decision in decision.kind == kind ? record.meant(by: decision, in: project).map { (decision, $0) } : nil }
    }

    /// Where the author put people, by who they are now. Everybody else stands where the board has room.
    public func places(on board: StoryBoard) -> [OnBoard: PinPlace] {
        // Of two who became one, the place that counts is where the one stood whose name stayed. The other one's is there if they are two again.
        let all = decisions(.standsAt), isOwn = { (one: (decision: Decision, who: ItemID)) in
            one.decision.names.first.flatMap { name in self.reading?.entity(one.who)?.label.isSameName(as: name.string) } ?? true
        }
        return (all.filter { !isOwn($0) } + all.filter(isOwn)).reduce(into: [:]) { result, one in
            guard let spot = Spot(one.decision.answer.string), spot.board == board.rawValue else { return }
            result[OnBoard(one.who, spot.relative)] = spot.at
        }
    }

    /// Keeps where the author put somebody. However many they moved, it is one undo.
    public func put(_ places: [OnBoard: PinPlace], on board: StoryBoard) throws {
        guard let reading else { throw AnswerProblem.wordsChanged }
        let before = decisions(.standsAt)
        try session.change(places.count == 1 ? "Move person" : "Move people") { project, ids in
            for (decision, who) in before {
                guard let spot = Spot(decision.answer.string), spot.board == board.rawValue, places[OnBoard(who, spot.relative)] != nil else { continue }
                project.removeDecision(decision.id)
            }
            // In the same order every time, so that the same move writes the same file.
            for (who, at) in places.sorted(by: { ($0.key.person.uuid.uuidString, $0.key.relative ?? "") < ($1.key.person.uuid.uuidString, $1.key.relative ?? "") }) {
                guard let entity = reading.entity(who.person) else { continue }
                _ = project.addDecision(
                    .standsAt, about: [.item(entity.id)], answer: ExactString(Spot(board, at, who.relative).text), names: [ExactString(entity.label)], in: entity.world, ids: &ids
                )
            }
            return nil
        }
    }

    /// Forgets where the author put anybody. Nothing happens if they moved nobody.
    public func forgetPlaces(on board: StoryBoard) throws {
        let theirs = decisions(.standsAt).filter { Spot($0.decision.answer.string)?.board == board.rawValue }
        guard !theirs.isEmpty else { return }
        try session.change("Put in order") { project, _ in
            for (decision, _) in theirs { project.removeDecision(decision.id) }
            return nil
        }
    }

    /// Who has died, because the author said so. The book isn't read for it: a death told, feared or lied about looks the same.
    public var dead: Set<ItemID> { Set(decisions(.died).map(\.who)) }

    public func setDead(_ id: ItemID, _ isDead: Bool) throws {
        guard let entity = reading?.entity(id) else { throw AnswerProblem.wordsChanged }
        let before = decisions(.died).filter { $0.who == entity.id }
        guard before.isEmpty == isDead else { return }
        try session.change(isDead ? "Has died" : "Is alive") { project, ids in
            for (decision, _) in before { project.removeDecision(decision.id) }
            if isDead { _ = project.addDecision(.died, about: [.item(entity.id)], names: [ExactString(entity.label)], in: entity.world, ids: &ids) }
            return nil
        }
    }
}
