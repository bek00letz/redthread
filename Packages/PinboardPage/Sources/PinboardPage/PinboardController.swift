import AppKit
import BoardSurface
import ProjectEditor
import ProjectModel
import ProjectSession

/// The pinboard in the place of the page. It shows what the book has pinned and turns what the author's hand does into calls to
/// the desk. It is worked out only while it can be seen.
public final class PinboardController: NSViewController, InPlaceOfPage, BoardOwner, NSMenuItemValidation, @preconcurrency NSServicesMenuRequestor {
    public let board = BoardView()
    public let desk: PinboardDesk
    let pictures: PinPictures
    private var session: ProjectSession { desk.session }
    private var project: Project { session.project }

    /// The author is done here and goes back to the page.
    public var onLeave: () -> Void = {}
    /// Whether somebody beside the board takes these pins if they are let go there. Whoever says yes shows it. Called with nil
    /// when they are no longer held there.
    public var mayGiveOutside: (Set<PinID>, _ place: CGPoint?) -> Bool = { _, _ in false }
    public var giveOutside: (Set<PinID>, _ place: CGPoint) -> Void = { _, _ in }
    /// Something can't be done, in words for the author.
    public var onProblem: (String) -> Void = { _ in }

    /// A note that is being written, and where it lies as long as it has no letter and isn't pinned.
    private(set) var writing: (id: BoardID, paper: NotePaper, new: (at: PinPlace, words: ExactString)?)?
    /// A new note keeps the name it has on the board when its first letter pins it, so nothing blinks.
    private var names: [PinID: BoardID] = [:]
    private var contents: Contents
    private var belongings: Belongings
    private var looks: [Subject: SubjectLook?] = [:]
    private var watching: NSKeyValueObservation?
    private var isShown = false
    let panel = SmallPanel()
    let large = LargePicture()

    public init(_ desk: PinboardDesk) {
        self.desk = desk
        pictures = PinPictures(desk.session)
        contents = Contents(desk.session.project)
        belongings = desk.session.project.belongings
        super.init(nibName: nil, bundle: nil)
        pictures.onArrival = { [weak self] in self?.refresh() }
        desk.session.observe(self) { [weak self] _ in self?.refresh() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    public override func loadView() {
        view = PinboardGround(board)
        board.owner = self
        board.look.accent = PageColor.line
        board.registerForDraggedTypes(desk.reader.types)
        board.setAccessibilityLabel("Pinboard")
        board.setAccessibilityIdentifier("Pinboard")
        board.emptyView = Self.empty(session.isEditable)
    }

    private static func empty(_ isEditable: Bool) -> NSView {
        let title = NSTextField(labelWithString: "Nothing pinned yet"), line = NSTextField(wrappingLabelWithString: isEditable ? "Drop a picture, a PDF or a link here, or double\u{2011}click to write a note." : "")
        title.font = .systemFont(ofSize: 17, weight: .semibold)
        line.font = .preferredFont(forTextStyle: .body)
        line.textColor = RowLook.quiet
        line.alignment = .center
        line.isSelectable = false
        line.preferredMaxLayoutWidth = 300
        let stack = NSStackView(views: isEditable ? [title, line] : [title])
        stack.orientation = .vertical
        stack.spacing = 6
        return stack
    }

    // MARK: Coming and going

    public override func viewWillAppear() {
        super.viewWillAppear()
        appear()
    }

    public override func viewDidAppear() {
        super.viewDidAppear()
        watching = view.window?.observe(\.firstResponder) { [weak self] window, _ in
            MainActor.assumeIsolated { self?.keyboardMoved(to: window.firstResponder) }
        }
    }

    public override func viewWillDisappear() {
        super.viewWillDisappear()
        watching = nil
        disappear()
    }

    func appear() {
        guard !isShown else { return }
        isShown = true
        desk.sight = { [weak self] in self.flatMap { $0.isShown && $0.board.visible.width > 0 ? $0.board.visible : nil } }
        refresh()
        // Once the pins are there. An empty board has nothing far from its middle to look at.
        if let last = session.memory.pinboard { board.viewport = BoardViewport(center: CGPoint(x: last.x, y: last.y), zoom: last.zoom) }
    }

    func disappear() {
        guard isShown else { return }
        endWriting()
        panel.close()
        rememberPlace()
        isShown = false
        pictures.keep([])
    }

    /// The author left the board. Whatever was picked is let go of, so that a day later one Escape leads back to the page, and
    /// Delete doesn't take away something they no longer think of.
    public func closed() { board.picked = [] }

    /// Where the author looks, for the next time.
    public func rememberPlace() {
        guard isShown, !desk.pins.isEmpty else { return }
        let now = board.viewport
        session.memory.pinboard = PinboardPlace(x: now.center.x, y: now.center.y, zoom: now.zoom)
    }

    public override func viewDidLayout() {
        super.viewDidLayout()
        let safe = view.safeAreaInsets
        if board.covered.top != safe.top || board.covered.left != safe.left || board.covered.right != safe.right { board.covered = safe }
    }

    public func focus() { view.window?.makeFirstResponder(board) }
    public var placeForKeyboard: NSView? { board }

    /// Letters grow and shrink with those on the page.
    public var textSize: CGFloat = PageLook.usualSize { didSet { board.textSize = textSize / PageLook.usualSize } }

    public override func keyDown(with event: NSEvent) {
        // With nothing picked there is nothing left to let go of but the board.
        if event.keyCode == 53 { onLeave() } else { super.keyDown(with: event) }
    }

    // MARK: Showing

    func name(_ pin: PinID) -> BoardID { names[pin] ?? BoardID(pin.uuid) }

    func pin(_ id: BoardID) -> Pin? { desk.pins.first { name($0.id) == id } }
    func pins(_ ids: Set<BoardID>) -> Set<PinID> { Set(desk.pins.filter { ids.contains(name($0.id)) }.map(\.id)) }
    func thread(_ id: BoardID) -> PinThread? { project.board?.threads.first { BoardID($0.id.uuid) == id } }

    private func look(_ subject: Subject) -> SubjectLook? {
        if let known = looks[subject] { return known }
        var look = SubjectLook(subject, in: project, contents)
        look?.firstName = desk.guide?.firstName(of: subject)
        looks[subject] = .some(look)
        return look
    }

    func owners(of pin: Pin) -> [SubjectLook] { belongings.owners(of: pin).compactMap(look) }
    func subject(of pin: Pin) -> Subject? { belongings.shown(by: pin) }

    func face(of pin: Pin) -> PinFace { PinFace(pin, owners: owners(of: pin), picture: pin.shows.asset == nil ? .waiting : pictures.shown(pin.shows, at: PinFace.size(pin.shows, pin.size))) }

    /// Shows what the project has now, and what the book calls everybody. Does nothing while nobody sees it.
    public func refresh() {
        guard isShown, isViewLoaded else { return }
        contents.update(project)
        belongings = project.belongings
        looks = [:]
        var shown = BoardContents(things: desk.pins.map { pin in
            let id = name(pin.id), at = CGPoint(x: pin.at.x, y: pin.at.y)
            if let someone = subject(of: pin), let look = look(someone) {
                return BoardThing(id, frame: CGRect(origin: at, size: BoardCard.size), .card(BoardCard(look.name, shortName: look.firstName, detail: look.line, kind: look.kind, icon: look.icon, color: look.color)))
            }
            return thing(id, at, face(of: pin))
        }, threads: (project.board?.threads ?? []).map { thread in
            BoardThread(BoardID(thread.id.uuid), from: .thing(name(thread.from)), to: .thing(name(thread.to)), label: thread.label.isEmpty ? nil : thread.label.string)
        })
        if let writing, let new = writing.new {
            shown.things.append(thing(writing.id, CGPoint(x: new.at.x, y: new.at.y), PinFace(new: "")))
        }
        board.show(shown)
        guard let writing, writing.new == nil else { return }
        // Undo can take the note away that is being written.
        if let pin = pin(writing.id) { writing.paper.strip = PinFace.Strip(owners(of: pin)) } else { endWriting() }
    }

    private func thing(_ id: BoardID, _ at: CGPoint, _ face: PinFace) -> BoardThing {
        BoardThing(id, frame: CGRect(origin: at, size: face.whole), .drawing(BoardDrawing(
            face.spoken, icon: PinFace.icon(face.shows), color: face.color, version: face.version
        ) { face.draw($0) }), sizing: session.isEditable ? face.sizing : nil)
    }

    /// Shows a pin that is there, with a ring around it.
    public func reveal(_ id: PinID) {
        board.picked = [name(id)]
        board.reveal(name(id))
    }

    // MARK: Writing a note

    /// An empty note at a place, to write in at once. It is pinned with its first letter.
    func beginNote(at place: CGPoint) {
        guard session.isEditable else { return }
        endWriting()
        let size = PinFace(new: "").whole, at = PinPlace(x: (place.x - size.width / 2).rounded(), y: (place.y - 20).rounded())
        write(BoardID("new-\(UUID().uuidString)"), .newPin(at), new: (at, ""))
    }

    func edit(_ pin: Pin) {
        guard session.isEditable, case .note = pin.shows else { return }
        endWriting()
        write(name(pin.id), .pin(pin.id), new: nil)
    }

    private func write(_ id: BoardID, _ jotting: Jotting, new: (PinPlace, ExactString)?) {
        let paper = NotePaper(session, desk.clipboard)
        paper.editor.onLeave = { [weak self] in
            self?.endWriting()
            self?.focus()
        }
        paper.editor.onLeftBehind = { [weak self] in self?.onProblem($0) }
        paper.editor.onNew = { [weak self] in
            guard let self, case .pin(let pin) = $0 else { return }
            names[pin] = id
            writing?.new = nil
            refresh()
        }
        session.endRun()
        writing = (id, paper, new)
        refresh()
        board.picked = []
        paper.editor.show(jotting, spoken: "Note")
        if let pin = pin(id) { paper.strip = PinFace.Strip(owners(of: pin)) }
        board.reveal(id)
        board.work(on: id, with: paper)
        paper.editor.focus()
    }

    func endWriting() {
        guard let writing else { return }
        self.writing = nil
        board.endWork()
        session.endRun()
        if let pin = pin(writing.id) { attempt { try desk.takeOffIfEmpty(pin.id) } }
        refresh()
    }

    private func keyboardMoved(to responder: NSResponder?) {
        guard let writing, let view = responder as? NSView, !view.isDescendant(of: writing.paper) else { return }
        // The window itself has the keyboard for a moment while it goes from one to the other.
        endWriting()
    }

    // MARK: What the hand does

    func attempt(_ work: () throws -> Void) {
        do { try work() } catch { NSSound.beep() }
    }

    public func board(_ board: BoardView, mayMove things: Set<BoardID>) -> Bool { session.isEditable }

    public func board(_ board: BoardView, didMove move: BoardMove) {
        let places = desk.pins.filter { move.things.contains(name($0.id)) }.map { ($0.id, PinPlace(x: $0.at.x + move.by.dx, y: $0.at.y + move.by.dy)) }
        attempt { try session.movePins(Dictionary(uniqueKeysWithValues: places)) }
    }

    public func board(_ board: BoardView, didSize id: BoardID, to frame: CGRect) {
        guard let pin = pin(id) else { return }
        // The strip that says whom it belongs to is no part of the picture.
        let foot = face(of: pin).sizing?.foot ?? 0
        attempt {
            try session.updatePin(pin.id) {
                $0.at = PinPlace(x: frame.minX, y: frame.minY)
                $0.size = PinSize(width: frame.width, height: frame.height - foot)
            }
        }
    }

    public func board(_ board: BoardView, mayTie from: BoardID, to: BoardID?) -> Bool {
        guard session.isEditable, let from = pin(from) else { return false }
        guard let to else { return true }
        guard let to = pin(to), to.id != from.id else { return false }
        return project.board?.threads.contains { Set([$0.from, $0.to]) == [from.id, to.id] } == false
    }

    public func board(_ board: BoardView, didTie from: BoardID, to: BoardID) {
        guard let from = pin(from), let to = pin(to) else { return }
        attempt { try session.tiePins(from.id, to.id) }
    }

    public func board(_ board: BoardView, mayGive things: Set<BoardID>, to id: BoardID) -> Bool {
        guard let someone = pin(id).flatMap(subject) else { return false }
        return desk.canGive(pins(things), to: someone)
    }

    public func board(_ board: BoardView, didGive things: Set<BoardID>, to id: BoardID) {
        guard let someone = pin(id).flatMap(subject) else { return }
        attempt { try desk.give(pins(things), to: someone) }
    }

    public func board(_ board: BoardView, holds things: Set<BoardID>, outsideAt place: CGPoint?) -> Bool { mayGiveOutside(pins(things), place) }
    public func board(_ board: BoardView, didGive things: Set<BoardID>, outsideAt place: CGPoint) { giveOutside(pins(things), place) }

    public func board(_ board: BoardView, asksForNewAt place: CGPoint) { beginNote(at: place) }

    public func board(_ board: BoardView, asksToOpen id: BoardID) {
        if let thread = thread(id) { return changeWords(of: thread) }
        guard let pin = pin(id) else { return }
        open(pin)
    }

    func open(_ pin: Pin) {
        switch pin.shows {
        case .note: edit(pin)
        case .clipping, .unknown: readClipping(pin)
        case .link(let address, _): openLink(address.string)
        case .picture, .pdf: showLarge(pin)
        case .card: if let someone = subject(of: pin) { desk.guide?.open(someone) }
        }
    }

    /// Only what a browser is for. An address from a file could name anything on this Mac.
    private func openLink(_ address: String) {
        guard let url = URL(string: address), ["http", "https"].contains(url.scheme?.lowercased()) else { return NSSound.beep() }
        NSWorkspace.shared.open(url)
    }

    public func board(_ board: BoardView, asksToRemove picked: Set<BoardID>) {
        guard session.isEditable else { return NSSound.beep() }
        let threads = Set((project.board?.threads ?? []).filter { picked.contains(BoardID($0.id.uuid)) }.map(\.id)), pins = pins(picked)
        guard !pins.isEmpty || !threads.isEmpty else { return }
        attempt { try session.takeOffBoard(pins, threads: threads) }
    }

    // MARK: What comes from elsewhere

    public func board(_ board: BoardView, mayTake drag: any NSDraggingInfo, on id: BoardID?) -> NSDragOperation {
        guard session.isEditable, desk.reader.canRead(drag.draggingPasteboard) else { return [] }
        if let id {
            // Only a card takes something, and not somebody else.
            guard pin(id).flatMap(subject) != nil, desk.reader.subject(on: drag.draggingPasteboard) == nil else { return [] }
        }
        let offered = drag.draggingSourceOperationMask
        return [NSDragOperation.copy, .generic, .link].first { offered.contains($0) } ?? []
    }

    public func board(_ board: BoardView, take drag: any NSDraggingInfo, on id: BoardID?, at place: CGPoint) -> Bool {
        let someone = id.flatMap(pin).flatMap(subject)
        return take(drag.draggingPasteboard, at: someone == nil ? place : nil, isDropped: true, belongingTo: someone)
    }

    /// Pins what is there. Photos and other apps may only promise a file, which then comes a moment later.
    @discardableResult
    func take(_ pasteboard: NSPasteboard, at place: CGPoint?, isDropped: Bool = false, belongingTo subject: Subject? = nil) -> Bool {
        let incoming = desk.reader.read(pasteboard)
        guard incoming.isEmpty else { return pin(incoming, at: place, isDropped: isDropped, belongingTo: subject) }
        return desk.reader.receive(pasteboard) { [weak self] in self?.pin($0, at: place, isDropped: isDropped, belongingTo: subject) }
    }

    @discardableResult
    func pin(_ incoming: [Incoming], at place: CGPoint?, isDropped: Bool = false, belongingTo subject: Subject? = nil) -> Bool {
        guard !incoming.isEmpty else {
            onProblem(PinboardDesk.canOnlyPin)
            return false
        }
        guard let new = try? desk.pin(incoming, at: place, isDropped: isDropped, belongingTo: subject) else {
            NSSound.beep()
            return false
        }
        board.picked = Set(new.map(name))
        if let first = new.first, isShown { board.reveal(name(first)) }
        return true
    }

    @objc public func paste(_ sender: Any?) { _ = take(.general, at: board.pointed) }

    /// What is picked, for another app or to pin it once more.
    @objc public func copy(_ sender: Any?) {
        CopiedPictures.shared.forget()
        let items = desk.pins.filter { board.picked.contains(name($0.id)) }.compactMap { pin in
            desk.reader.item(pin.shows, picture: { try? self.session.packageOfPictures.picture($0) })
        }
        guard !items.isEmpty else { return NSSound.beep() }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(items)
    }

    @objc public override func selectAll(_ sender: Any?) { board.picked = Set(desk.pins.map { name($0.id) }) }

    public func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(paste): session.isEditable && desk.reader.canRead(.general)
        case #selector(copy(_:)): !pins(board.picked).isEmpty
        case #selector(selectAll): !desk.pins.isEmpty
        default: true
        }
    }

    // MARK: From an iPhone or iPad

    public override func validRequestor(forSendType sent: NSPasteboard.PasteboardType?, returnType returned: NSPasteboard.PasteboardType?) -> Any? {
        if session.isEditable, sent == nil, let returned, IncomingReader.fromDevices.contains(returned) { return self }
        return super.validRequestor(forSendType: sent, returnType: returned)
    }

    public func readSelection(from board: NSPasteboard) -> Bool { take(board, at: menuPlace) }
    public func writeSelection(to board: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool { false }

    /// Where the menu was opened that something comes from.
    var menuPlace: CGPoint?
}

/// Behind the board, and all around it.
private final class PinboardGround: NSView {
    init(_ board: BoardView) {
        super.init(frame: NSRect(x: 0, y: 0, width: 760, height: 700))
        board.frame = bounds
        board.autoresizingMask = [.width, .height]
        addSubview(board)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}
