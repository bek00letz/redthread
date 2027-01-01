import AppKit
import BoardSurface
import ProjectEditor
import ProjectModel
import ProjectSession

/// What the pinboard has to ask the rest of the app.
@MainActor
public protocol PinboardGuide: AnyObject {
    /// Everybody and everything a pin can belong to, with the scene last written in on top.
    var choices: [SubjectChoice] { get }
    /// Somebody the reading found becomes part of the book, so that something can belong to them. Called within the undo of
    /// what the author does. Nothing happens for whoever is in the book already.
    func confirm(_ subject: Subject) throws
    /// The author wants to go to a scene, or see somebody's card.
    func open(_ subject: Subject)
    /// The first name of a person, as far as the book calls them by it. Nil for everybody and everything else.
    func firstName(of subject: Subject) -> String?
}

extension PinboardGuide {
    public func firstName(of subject: Subject) -> String? { nil }
}

/// One line in "Belongs to…".
public struct SubjectChoice: Identifiable, Equatable {
    public let id: Subject
    public let look: SubjectLook

    public init(_ id: Subject, _ look: SubjectLook) { (self.id, self.look) = (id, look) }
}

/// The one place where something is put on the pinboard, given to somebody or taken off, whoever asks: the board itself, a card
/// in the panel, a row of the sidebar. It works whether the board is open or not. Nothing here happens by itself.
@MainActor
public final class PinboardDesk {
    public let session: ProjectSession
    public let reader: IncomingReader
    public let clipboard: Clipboard
    public weak var guide: (any PinboardGuide)?

    /// - Parameter clipboard: what the app calls its own words on the clipboard.
    public init(_ session: ProjectSession, clipboard type: String) {
        self.session = session
        clipboard = Clipboard(type: type)
        reader = IncomingReader(type: type, book: session.project.id)
    }

    public var hasPins: Bool { session.project.board?.pins.isEmpty == false }
    var pins: [Pin] { session.project.board?.pins ?? [] }

    /// What the author sees of the board, or saw last.
    var sight: () -> CGRect? = { nil }

    /// Where a pin lies and how much room it takes.
    private func frames() -> [CGRect] {
        let belongings = session.project.belongings
        return pins.map { pin in
            var size = PinFace.size(pin.shows, pin.size)
            if !belongings.owners(of: pin).isEmpty { size.height += PinFace.Strip.height }
            return CGRect(origin: CGPoint(x: pin.at.x, y: pin.at.y), size: size)
        }
    }

    private var middle: CGPoint {
        if let sight = sight() { return CGPoint(x: sight.midX, y: sight.midY) }
        if let last = session.memory.pinboard { return CGPoint(x: last.x, y: last.y) }
        let all = frames().reduce(CGRect.null) { $0.union($1) }
        return all.isNull ? .zero : CGPoint(x: all.midX, y: all.midY)
    }

    private func spot(_ size: CGSize, near place: CGPoint?) -> PinPlace {
        let corner = FreeSpot.corner(for: size, near: place ?? middle, among: frames(), in: sight())
        return PinPlace(x: corner.x.rounded(), y: corner.y.rounded())
    }

    // MARK: Putting something there

    /// Pins what came in, as one undo.
    /// - Parameters:
    ///   - place: where its middle should be. Without one it goes to a free spot in sight.
    ///   - isDropped: it lies exactly there, also on top of something else. What comes along with it lies beside it.
    ///   - subject: whom it belongs to from the start.
    /// - Returns: what is there now, also a card that was there already.
    @discardableResult
    public func pin(_ incoming: [Incoming], at place: CGPoint? = nil, isDropped: Bool = false, belongingTo subject: Subject? = nil) throws -> [PinID] {
        guard session.isEditable, !incoming.isEmpty else { return [] }
        return try session.together(incoming.count == 1 ? "Pin" : "Pin \(incoming.count) things") {
            if let subject { try guide?.confirm(subject) }
            return try incoming.enumerated().compactMap { index, one in
                let isExact = isDropped && index == 0
                @MainActor func at(_ size: CGSize) -> PinPlace {
                    guard isExact, let place else { return spot(size, near: place) }
                    return PinPlace(x: (place.x - size.width / 2).rounded(), y: (place.y - size.height / 2).rounded())
                }
                switch one {
                case .subject(let someone): return try show(someone, at: place.map { _ in at(BoardCard.size) })
                case .pin(let content, let chosen, let file):
                    var size = PinFace.size(content, chosen)
                    if subject != nil { size.height += PinFace.Strip.height }
                    let files = content.asset.flatMap { asset in file.map { [asset: $0] } } ?? [:]
                    return try session.addPin(content, at: at(size), size: chosen, belongingTo: [subject].compactMap(\.self), bringing: files)
                }
            }
        }
    }

    /// A note of the author's that comes from somewhere else in the app. It is theirs like one written on the board: the app
    /// must never call this with words of its own.
    @discardableResult
    public func addNote(_ words: String, belongingTo subject: Subject? = nil) throws -> PinID? {
        words.allSatisfy(\.isWhitespace) ? nil : try pin([.note(words)], belongingTo: subject).first
    }

    /// Where a new note for somebody goes that is written somewhere else: a free spot in sight.
    func placeForNote() -> PinPlace {
        let size = PinFace(new: "").whole
        return spot(CGSize(width: size.width, height: size.height + PinFace.Strip.height), near: nil)
    }

    /// How somebody looks, also one the reading found and the book doesn't have yet.
    func look(of subject: Subject) -> SubjectLook? {
        SubjectLook(subject, in: session.project, Contents(session.project)) ?? guide?.choices.first { $0.id == subject }?.look
    }

    /// Brings somebody or something of the book here. There is only one of each, so a card that is there already is that card.
    /// - Parameter place: moves it there. Without one it stays where it is, or gets a free spot.
    @discardableResult
    public func show(_ subject: Subject, at place: PinPlace? = nil) throws -> PinID? {
        guard session.isEditable else { return nil }
        return try session.together("Show on pinboard") {
            try guide?.confirm(subject)
            if let known = card(of: subject) {
                if let place { try session.movePins([known: place]) }
                return known
            }
            guard isInBook(subject) else { throw EditError.noSuchItem }
            return try session.addPin(.card(subject), at: place ?? spot(BoardCard.size, near: nil))
        }
    }

    /// The same for several, as one undo.
    public func show(_ subjects: [Subject]) throws -> [PinID] {
        try session.together("Show on pinboard") { try subjects.compactMap { try show($0) } }
    }

    /// Nothing is ever pinned that the book doesn't know, such as a scene that was deleted while it was dragged.
    private func isInBook(_ subject: Subject) -> Bool {
        let project = session.project
        return switch subject.form {
        case .item: project.item(ItemID(subject.uuid)) != nil
        case .scene: project.section(of: NoteOwner.scene(SceneID(subject.uuid))) != nil
        case .section: project.sections[SectionID(subject.uuid)] != nil
        default: false
        }
    }

    /// The card of somebody on the pinboard, also under an identity they had before they were joined.
    public func card(of subject: Subject) -> PinID? {
        let belongings = session.project.belongings
        return pins.first { pin in
            guard case .card(let own, _) = pin.shows else { return false }
            return own == subject || belongings.shown(by: pin) == subject
        }?.id
    }

    static let canOnlyPin = "Only pictures, PDFs, links and words can be pinned."

    /// A note without words goes away, as an empty post-it would.
    func takeOffIfEmpty(_ id: PinID) throws {
        guard case .note(let words) = pins.first(where: { $0.id == id })?.shows, words.string.allSatisfy(\.isWhitespace) else { return }
        try session.takeOffBoard([id])
    }

    // MARK: Belonging

    /// Whether these can belong to somebody. A card is somebody, and belongs to nobody.
    func canGive(_ ids: Set<PinID>, to subject: Subject) -> Bool {
        guard session.isEditable, !ids.isEmpty else { return false }
        let belongings = session.project.belongings
        let given = pins.filter { ids.contains($0.id) }
        if given.contains(where: { if case .card = $0.shows { true } else { false } }) { return false }
        return given.contains { !belongings.owners(of: $0).contains(subject) }
    }

    /// Those all of these belong to.
    func owners(of ids: Set<PinID>) -> Set<Subject> {
        let belongings = session.project.belongings
        let each = pins.filter { ids.contains($0.id) }.map { Set(belongings.owners(of: $0)) }
        guard var all = each.first else { return [] }
        for some in each.dropFirst() { all.formIntersection(some) }
        return all
    }

    func give(_ ids: Set<PinID>, to subject: Subject) throws {
        try session.together("Belongs to") {
            try guide?.confirm(subject)
            let belongings = session.project.belongings
            for pin in pins where ids.contains(pin.id) && !belongings.owners(of: pin).contains(subject) { try session.givePin(pin.id, to: subject) }
        }
    }

    func take(_ ids: Set<PinID>, from subject: Subject) throws {
        try session.together("No longer belongs to") {
            let belongings = session.project.belongings
            for pin in pins where ids.contains(pin.id) && belongings.owners(of: pin).contains(subject) { try session.takePin(pin.id, from: subject) }
        }
    }
}
