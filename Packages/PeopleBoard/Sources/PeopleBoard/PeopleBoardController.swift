import AppKit
import BoardSurface
import ProjectEditor
import ProjectModel
import ProjectSession
import StoryFacts
import StoryReading
import StoryTime

/// The people of the book in the place of the page. It draws itself, and is worked out only while it can be seen.
public final class PeopleBoardController: NSViewController, InPlaceOfPage, BoardOwner, NSMenuItemValidation {
    public let board = BoardView()
    public let desk: PeopleDesk
    private var session: ProjectSession { desk.session }
    private var reader: BookReader { desk.reader }

    /// The author is done here and goes back to the page.
    public var onLeave: () -> Void = {}
    /// The author wants to see somebody's card, beside the board.
    public var onOpenCard: (ItemID) -> Void = { _ in }
    /// The author wants to go to these words.
    public var onGo: (Passage, SectionID) -> Void = { _, _ in }

    private(set) var people: [BoardID: PeopleCast.Person] = [:]
    private(set) var lines = PeopleLines([], [:])
    private var isShown = false
    /// A tie the author has just added, until it is there.
    var said: Tie?
    let panel = SmallPanel()
    /// Tests look at the menu instead.
    lazy var showMenu: (NSMenu, CGPoint) -> Void = { [weak self] menu, place in menu.popUp(positioning: nil, at: place, in: self?.board) }

    public init(_ desk: PeopleDesk) {
        self.desk = desk
        super.init(nibName: nil, bundle: nil)
        // It tells of every change of the book as well.
        desk.reader.observe(self) { [weak self] in if $0 == .reading { self?.refresh() } }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    public override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 760, height: 700))
        board.frame = view.bounds
        board.autoresizingMask = [.width, .height]
        view.addSubview(board)
        board.owner = self
        board.look.accent = PageColor.line
        board.setAccessibilityLabel("People")
        board.setAccessibilityIdentifier("PeopleBoard")
        board.emptyView = Self.empty()
    }

    private static func empty() -> NSView {
        let title = NSTextField(labelWithString: "Nobody here yet"), line = NSTextField(wrappingLabelWithString: "Whoever you write about will appear here.")
        title.font = .systemFont(ofSize: 17, weight: .semibold)
        line.font = .preferredFont(forTextStyle: .body)
        line.textColor = RowLook.quiet
        line.alignment = .center
        line.isSelectable = false
        line.preferredMaxLayoutWidth = 300
        let stack = NSStackView(views: [title, line])
        stack.orientation = .vertical
        stack.spacing = 6
        return stack
    }

    // MARK: Coming and going

    public override func viewWillAppear() {
        super.viewWillAppear()
        appear()
    }

    public override func viewWillDisappear() {
        super.viewWillDisappear()
        disappear()
    }

    func appear() {
        guard !isShown else { return }
        isShown = true
        refresh()
        // Once everybody is there. An empty board has nothing far from its middle to look at.
        board.open(at: session.memory.people.map { BoardViewport(center: CGPoint(x: $0.x, y: $0.y), zoom: $0.zoom) })
    }

    func disappear() {
        guard isShown else { return }
        panel.close()
        rememberPlace()
        (isShown, said) = (false, nil)
    }

    /// The author left the board. Whatever was picked is let go of, so that a day later one Escape leads back to the page.
    public func closed() { board.picked = [] }

    /// Where the author looks and where everybody stands, for the next time.
    public func rememberPlace() {
        guard isShown, !people.isEmpty else { return }
        desk.remember()
        // A board that draws itself anew is seen as a whole again.
        guard !session.memory.stood.isEmpty else { return session.memory.people = nil }
        session.memory.people = board.chosenViewport.map { PinboardPlace(x: $0.center.x, y: $0.center.y, zoom: $0.zoom) }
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

    /// Shows what the book says now. Does nothing while nobody sees it.
    public func refresh() {
        guard isShown, isViewLoaded else { return }
        desk.update()
        lines = PeopleLines(desk.cast.lines, desk.places)
        people = Dictionary(desk.cast.people.map { (PeopleLines.id($0.id), $0) }, uniquingKeysWith: { first, _ in first })
        let picked = Set(board.picked.map(current))
        show()
        if board.picked != picked {
            board.picked = picked.filter { people[$0] != nil || lines.lines[$0] != nil }
            show()
        }
        // What the author has just said two of them are is what they look at, wherever the two stand now.
        guard let said, let line = lines.lines.first(where: { $0.value.contains { line in line.ties.contains { $0.isSame(as: said) } } })?.key else { return }
        self.said = nil
        board.picked = [line]
        show()
        board.reveal(line)
    }

    /// Who or what is meant by something that was here a moment ago. Another name brings another identity, and a menu that is open
    /// meanwhile, a thread that is being drawn, or what is picked, still has the one from before.
    func current(_ id: BoardID) -> BoardID {
        guard people[id] == nil, lines.lines[id] == nil, let reading = reader.reading else { return id }
        return PeopleLines.id(id, now: reading.current)
    }

    /// One person is picked: the others say how much they have in common with them.
    private var picked: PeopleCast.Person? { board.picked.count == 1 ? board.picked.first.flatMap { people[$0] }.flatMap { isThere($0) ? $0 : nil } : nil }

    /// They are in a scene of the book, and not only named in it.
    private func isThere(_ person: PeopleCast.Person) -> Bool { person.id.relative == nil && desk.cast.scenes.count(.item(person.id.person)) > 0 }

    private func show() {
        let dead = reader.dead, picked = picked
        let asking = Set((reader.reading?.questions ?? []).isEmpty ? [] : reader.questions.flatMap { question in if case .family(let tie) = question.subject { [tie.one, tie.two] } else { [ItemID]() } })
        board.show(BoardContents(things: desk.cast.people.compactMap { person in
            guard let place = desk.places[person.id] else { return nil }
            return BoardThing(PeopleLines.id(person.id), frame: CGRect(origin: place, size: PeopleLayout.size), .card(BoardCard(
                person.name, shortName: person.shortName, detail: detail(of: person, picked, isAsked: person.id.relative == nil && asking.contains(person.id.person)),
                kind: person.look.kind, showsKind: false, icon: person.look.icon, color: person.look.color,
                ended: person.id.relative == nil && dead.contains(person.id.person) ? "Died" : nil, isOpenPlace: person.isOpen
            )))
        }, threads: lines.threads.filter(isSeen)), current: current)
    }

    /// Family always, and the rest for whoever is picked. All friends and enemies at once would be a tangle.
    private func isSeen(_ thread: BoardThread) -> Bool {
        thread.style == .family || board.picked.contains(thread.id) || !board.picked.isDisjoint(with: thread.from.things + thread.to.things)
    }

    private func detail(of person: PeopleCast.Person, _ picked: PeopleCast.Person?, isAsked: Bool) -> String {
        if person.id.relative != nil { return "Not named yet" }
        if let picked, picked.id != person.id, isThere(person) { return desk.cast.scenes.said(.item(person.id.person), with: .item(picked.id.person)) }
        if let difference = person.difference { return difference }
        // What is only supposed is never drawn. Their card asks about it.
        if isAsked { return "A question on the card" }
        if let said = desk.cast.scenes.said(.item(person.id.person)) { return said }
        // Whoever is only talked about is in no scene. In a language the rules can't read nobody can say who is, but this is still so.
        return switch person.mentions {
        case 0: "Not in the text yet"
        case 1: "Mentioned once"
        default: "Mentioned \(person.mentions) times"
        }
    }

    /// Shows somebody who is there, with a ring around them.
    public func reveal(_ id: ItemID) {
        guard let id = reader.reading.map({ PeopleLines.id(OnBoard($0.current(id))) }), people[id] != nil else { return }
        board.picked = [id]
        show()
        board.reveal(id)
    }

    // MARK: What the hand does

    func attempt(_ work: () throws -> Void) {
        do { try work() } catch { NSSound.beep() }
    }

    public func board(_ board: BoardView, mayMove things: Set<BoardID>) -> Bool { session.isEditable }
    public func board(_ board: BoardView, didMove move: BoardMove) { attempt { try desk.move(move.things.compactMap { people[current($0)]?.id }, by: move.by) } }
    public func board(_ board: BoardView, didPick picked: Set<BoardID>) { show() }
    public func board(_ board: BoardView, didClick id: BoardID) { open(id) }
    public func board(_ board: BoardView, asksToOpen id: BoardID) { open(id) }

    private func open(_ id: BoardID) {
        let id = current(id)
        // Whose mother it is has the card on which the book's words are.
        if let person = people[id] { onOpenCard(person.id.person) } else { openWords(of: id) }
    }

    /// The words of the book that say what a line says.
    func openWords(of id: BoardID) {
        let id = current(id)
        guard let paper = paper(for: id), let rect = board.place(of: id)?.intersection(board.bounds), !rect.isNull else { return }
        panel.open(paper, .beside(rect, of: board, .maxY))
    }

    func paper(for id: BoardID) -> TiePaper? {
        guard let reading = reader.reading, let lines = lines.lines[id], !lines.isEmpty else { return nil }
        let parts = lines.flatMap { line -> [TiePaper.Part] in
            let quotes = line.ties.isEmpty ? [line.quotes] : line.ties.map(\.quotes)
            return zip(line.sentences, quotes).enumerated().map { index, said in
                let (sentence, quotes) = said, tie = line.ties.isEmpty ? nil : line.ties[index]
                return TiePaper.Part(sentence: sentence, isAuthors: quotes.isEmpty, places: quotes.compactMap { quote in
                    let now = reader.place(of: quote)
                    guard let section = now.section, let words = now.passage, let sentence = reading.sentence(around: quote) else { return nil }
                    return TiePaper.Place(sentence: sentence, chapter: desk.chapter(section), passage: words, section: section)
                }, no: session.isEditable ? tie : nil)
            }
        }
        // A brother and a sister have one mother, and she is said once.
        var seen: Set<String> = []
        return TiePaper(parts.filter { seen.insert($0.sentence).inserted }, onGo: { [weak self] place in
            self?.panel.close()
            self?.onGo(place.passage, place.section)
        }, onNo: { [weak self] tie in
            self?.panel.close()
            self?.say(tie, isTrue: false)
        })
    }

    public func board(_ board: BoardView, menuFor picked: Set<BoardID>, at place: CGPoint) -> NSMenu? {
        let menu = NSMenu()
        if picked.count == 1, let id = picked.first {
            if let person = people[id] {
                menu.items = [.doing(person.id.relative == nil ? "Open the card" : "Open the card of whose it is") { [weak self] in self?.open(id) }]
                if session.isEditable, person.id.relative == nil, !person.isOpen {
                    let isDead = reader.dead.contains(person.id.person), item = NSMenuItem.doing("Has died") { [weak self] in
                        self?.attempt { try self?.reader.setDead(person.id.person, !isDead) }
                    }
                    item.state = isDead ? .on : .off
                    menu.items += [.separator()]
                    if self.board(board, mayTie: id, to: nil), people.count > 1 {
                        let tie = NSMenuItem.doing("Tie to somebody") { [weak self] in self?.board.startThread(nil) }
                        tie.keyEquivalent = "t"
                        tie.keyEquivalentModifierMask = []
                        menu.items.append(tie)
                    }
                    menu.items.append(item)
                }
            } else if lines.lines[id] != nil {
                menu.items = [.doing("Show the words") { [weak self] in self?.openWords(of: id) }]
            }
        } else if picked.isEmpty, !people.isEmpty {
            menu.items = [
                .doing("Show everybody") { [weak self] in self?.board.zoomToFit(nil) }, .doing("Actual size") { [weak self] in self?.board.zoomToActualSize(nil) },
            ]
            if session.isEditable { menu.items += [.separator(), .doing("Put in order") { [weak self] in self?.putInOrder(nil) }] }
        }
        return menu.items.isEmpty ? nil : menu
    }

    @objc public func putInOrder(_ sender: Any?) {
        attempt { try desk.putInOrder() }
        refresh()
        board.lookFromTheBeginning()
    }

    @objc public override func selectAll(_ sender: Any?) { board.picked = Set(people.keys) }

    public func validateMenuItem(_ item: NSMenuItem) -> Bool {
        item.action == #selector(putInOrder) ? session.isEditable && !people.isEmpty : item.action == #selector(selectAll) ? !people.isEmpty : true
    }
}
