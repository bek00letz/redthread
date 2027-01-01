import AppKit
import BoardSurface
import PeopleBoard
import ProjectEditor
import ProjectModel
import ProjectSession
import StoryFacts
import StoryReading
import StoryTime

/// Who is where in the book, and with whom: everybody is a line, every scene a stop. It draws itself from the reading, and is worked
/// out only while it can be seen.
public final class ScenesBoardController: NSViewController, InPlaceOfPage, BoardOwner {
    public let board = BoardView()
    private let session: ProjectSession, reader: BookReader

    /// The author is done here and goes back to the page.
    public var onLeave: () -> Void = {}
    /// The author wants to see somebody's card, beside the board.
    public var onOpenCard: (ItemID) -> Void = { _ in }
    /// The author wants to go to these words.
    public var onGo: (Passage, SectionID) -> Void = { _, _ in }
    /// What a section is called in the sidebar.
    public var chapter: (SectionID) -> String = { _ in "" }

    private(set) var cast = ScenesCast.nobody
    private(set) var layout = ScenesLayout(rows: 0, main: nil, stops: [])
    private var isShown = false
    /// The author asked for the scenes of a long book.
    private(set) var showsScenes = false
    /// Who was brought up from below the lines, for as long as the board is open.
    private var brought: [Who] = []
    /// Whose line the author follows. The others step back.
    private(set) var followed: Who?
    private var rows: [BoardID: Int] = [:], stops: [BoardID: Int] = [:], lines: [BoardID: (row: Int, piece: ScenesLayout.Piece)] = [:]
    let panel = SmallPanel()
    private let edge = NamesAtEdge()
    /// Tests look at the menu instead.
    lazy var showMenu: (NSMenu, CGPoint) -> Void = { [weak self] menu, place in menu.popUp(positioning: nil, at: place, in: self?.board) }

    private static let more: BoardID = "more"

    public init(_ session: ProjectSession, _ reader: BookReader) {
        (self.session, self.reader) = (session, reader)
        super.init(nibName: nil, bundle: nil)
        // It tells of every change of the book as well.
        reader.observe(self) { [weak self] in if $0 == .reading { self?.refresh() } }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    public override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 760, height: 700))
        for part in [board, edge] as [NSView] {
            part.frame = view.bounds
            part.autoresizingMask = [.width, .height]
            view.addSubview(part)
        }
        board.owner = self
        board.look.accent = PageColor.line
        board.setAccessibilityLabel("Scenes")
        board.setAccessibilityIdentifier("ScenesBoard")
    }

    /// Nothing to draw yet, and why.
    private func showEmpty() {
        let (title, line) = if cast.isUnread {
            ("Nobody was found yet", "Names can’t be read in the language of this book so far.")
        } else if cast.rows.isEmpty, !reader.isAtRest {
            ("Reading the book", "The lines come as soon as somebody was found in two scenes.")
        } else {
            ("No lines yet", "They begin once somebody comes back in another scene.")
        }
        guard (board.emptyView as? EmptyWords)?.title != title else { return }
        board.emptyView = EmptyWords(title, line)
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
        board.open(at: session.memory.scenes.map { BoardViewport(center: CGPoint(x: $0.x, y: $0.y), zoom: $0.zoom) })
    }

    func disappear() {
        guard isShown else { return }
        panel.close()
        rememberPlace()
        isShown = false
    }

    /// The author left the board. Whatever was picked is let go of, so that a day later one Escape leads back to the page.
    public func closed() {
        board.picked = []
        followed = nil
        brought = []
        // Where they looked among the scenes is nowhere among the chapters.
        if showsScenes { (showsScenes, session.memory.scenes) = (false, nil) }
    }

    /// Where the author looks, for the next time.
    public func rememberPlace() {
        guard isShown, !cast.rows.isEmpty else { return }
        session.memory.scenes = board.chosenViewport.map { PinboardPlace(x: $0.center.x, y: $0.center.y, zoom: $0.zoom) }
    }

    public func focus() { view.window?.makeFirstResponder(board) }
    public var placeForKeyboard: NSView? { board }

    /// Letters grow and shrink with those on the page.
    public var textSize: CGFloat = PageLook.usualSize {
        didSet {
            board.textSize = textSize / PageLook.usualSize
            edge.textSize = board.textSize
        }
    }

    public override func keyDown(with event: NSEvent) {
        // With nothing picked there is nothing left to let go of but the board.
        if event.keyCode == 53 { onLeave() } else { super.keyDown(with: event) }
    }

    // MARK: Showing

    /// Shows what the book says now. Does nothing while nobody sees it.
    public func refresh() {
        guard isShown, isViewLoaded, let reading = reader.reading else { return }
        func now(_ one: Who) -> Who { if case .item(let id) = one { .item(reading.current(id)) } else { one } }
        (brought, followed) = (brought.map(now), followed.map(now))
        cast = ScenesCast(reading, in: session.project, showsScenes: showsScenes, brought: brought)
        layout = ScenesLayout(rows: cast.rows.count, main: cast.rows.firstIndex { $0.who == cast.main }, stops: cast.stops.enumerated().map { index, stop in
            .init(
                who: Set(cast.rows.indices.filter { stop.who.contains(cast.rows[$0].who) }), near: Set(cast.rows.indices.filter { !stop.isWithout(cast.rows[$0].who) }),
                chapter: cast.stops[..<index].lastIndex { $0.section != stop.section }.map { $0 + 1 } ?? 0, isLoose: stop.isLoose
            )
        })
        if let one = followed, !cast.rows.contains(where: { $0.who == one }) { followed = nil }
        rows = Dictionary(cast.rows.indices.map { (id(of: cast.rows[$0].who), $0) }, uniquingKeysWith: { first, _ in first })
        stops = Dictionary(cast.stops.indices.map { (cast.stops[$0].id, $0) }, uniquingKeysWith: { first, _ in first })
        lines = [:]
        for (row, pieces) in layout.pieces.enumerated() {
            for (number, piece) in pieces.enumerated() { lines[BoardID("line \(id(of: cast.rows[row].who)) \(number)")] = (row, piece) }
        }
        showEmpty()
        show()
    }

    private func id(of one: Who) -> BoardID {
        switch one {
        case .item(let id): BoardID(id.uuid)
        case .narrator(let section): BoardID("narrator \(section)")
        }
    }

    /// Who is meant by something that was here a moment ago. Another name brings another identity.
    private func current(_ id: BoardID) -> BoardID {
        guard rows[id] == nil, stops[id] == nil, lines[id] == nil, let reading = reader.reading else { return id }
        return BoardID(id.name.split(separator: " ").map { word in UUID(uuidString: String(word)).map { reading.current(ItemID($0)).uuid.uuidString } ?? String(word) }.joined(separator: " "))
    }

    /// The number of a line's colour. It goes by who comes first in the book, so that it stays when rows change places.
    private func colors() -> [Int: Int] {
        var all: [Int: Int] = [:]
        for stop in cast.stops {
            for one in stop.who { if let row = rows[id(of: one)], cast.rows[row].who != cast.main, all[row] == nil { all[row] = all.count } }
        }
        return all
    }

    private func show() {
        guard !cast.rows.isEmpty else { edge.names = []; return board.show(BoardContents(), current: current) }
        let colors = colors(), look = board.look, focus = followed.flatMap { rows[id(of: $0)] }
        func isQuiet(_ row: Int) -> Bool { focus.map { $0 != row } ?? false }

        var things = cast.rows.enumerated().map { index, row in
            var card = BoardCard(
                row.name, shortName: row.shortName, detail: detail(of: index, focus), kind: row.kind, showsKind: false, icon: row.icon, color: row.color,
                mark: LineColors.color(colors[index], isQuiet: false)
            )
            if case .item(let id) = row.who, reader.dead.contains(id) { card.ended = "Died" }
            return BoardThing(id(of: row.who), frame: CGRect(origin: CGPoint(x: 0, y: layout.home(index) - ScenesLayout.cardSize.height / 2), size: ScenesLayout.cardSize), .card(card), isFixed: true)
        }
        for (index, stop) in cast.stops.enumerated() {
            guard let frame = layout.frame(of: index) else { continue }
            let here = stop.who.compactMap { rows[id(of: $0)] }
            let drawing = ScenesDrawing.stop(
                name(of: stop), color: here.count == 1 ? LineColors.plain(colors[here[0]], isQuiet: isQuiet(here[0])) : nil,
                isQuiet: focus.map { !here.contains($0) } ?? false, isLoose: stop.isLoose, thin: layout.thin
            )
            things.append(BoardThing(stop.id, frame: frame, .drawing(drawing), isFixed: true))
        }
        things += headings(look.accent)
        if let more = moreWords {
            let width = min(ScenesDrawing.width(more, .quiet) + 40, 420)
            things.append(BoardThing(Self.more, frame: CGRect(x: 0, y: layout.home(cast.rows.count - 1) + 52, width: width, height: 28), .drawing(ScenesDrawing.more(more, isMenu: cast.others.count > 1)), isFixed: true))
        }

        // Whoever is followed lies in front, and then the red line.
        let order = cast.rows.indices.sorted { ($0 == focus ? 2 : colors[$0] == nil ? 1 : 0, $0) < ($1 == focus ? 2 : colors[$1] == nil ? 1 : 0, $1) }
        let threads = order.flatMap { row in
            layout.pieces[row].enumerated().map { number, piece in
                let main = colors[row] == nil, width = (main ? 6.5 : 4.5) * layout.thin, name = cast.rows[row].name
                let color = LineColors.color(colors[row], isQuiet: isQuiet(row)), way = Array(piece.points.dropFirst().dropLast()), line = BoardID("line \(id(of: cast.rows[row].who)) \(number)")
                let from = BoardThread.End.loose(piece.points[0]), to = BoardThread.End.loose(piece.points[piece.points.count - 1])
                if case .away(let count) = piece.kind {
                    let words = "Away for \(cast.counted(count))", middle = CGPoint(x: (piece.points[0].x + piece.points[1].x) / 2, y: piece.points[0].y)
                    return BoardThread(line, from: from, to: to, shape: .straight, style: .init(color, width: max(1.5, width * 0.4), isDashed: true), label: words, keepsWords: true, name: "\(name), \(words.lowercased())", way: [middle])
                }
                // Only the chapters. The stops say the rest, and a scene without a title is called by its whole beginning.
                let ends = [piece.from, piece.to].map { cast.stops[$0].isLoose ? "not placed" : chapter(cast.stops[$0].section) }
                let between = ends[0] == ends[1] ? ends[0] : "\(ends[0]) to \(ends[1])"
                // A way of its own, also where it goes straight on.
                let middle = CGPoint(x: (piece.points[0].x + piece.points[piece.points.count - 1].x) / 2, y: piece.points[0].y)
                return BoardThread(line, from: from, to: to, shape: .straight, style: .init(color, width: width), name: "\(name), \(between)", way: way.isEmpty ? [middle] : way, endsInBar: piece.ends)
            }
        }
        var contents = BoardContents(things: things, threads: threads)
        contents.isInOrder = true
        board.show(contents, current: current)
        edge.names = cast.rows.indices.map { .init(text: cast.rows[$0].shortName ?? cast.rows[$0].name, color: LineColors.plain(colors[$0], isQuiet: isQuiet($0))) }
        placeNames()
    }

    private func detail(of row: Int, _ focus: Int?) -> String {
        let one = cast.rows[row].who
        guard let focus, focus != row else { return cast.scenes.said(one) ?? "" }
        return cast.scenes.said(one, with: cast.rows[focus].who)
    }

    /// Where a stop is, for VoiceOver.
    private func place(_ index: Int) -> String {
        let stop = cast.stops[index]
        return [stop.title, stop.isLoose ? "not placed" : chapter(stop.section)].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private func name(of stop: ScenesCast.Stop) -> String {
        let names = stop.who.compactMap { rows[id(of: $0)] }.map { cast.rows[$0].name }
        return [stop.title, stop.isLoose ? "Not placed" : chapter(stop.section)].filter { !$0.isEmpty }.joined(separator: ", ") + ". " + names.formatted(.list(type: .and).locale(Locale(identifier: "en")))
    }

    /// Who has no line, in a few words.
    private var moreWords: String? {
        guard let first = cast.others.first else { return nil }
        // A menu with one entry would be a click for nothing.
        if cast.others.count == 1 { return "Show \(inSentence(first))" }
        let people = "\(cast.others.count) more people"
        return cast.others.allSatisfy { cast.scenes.count($0.who) == 1 } ? "\(people), in one scene each" : people
    }

    private func inSentence(_ one: (who: Who, name: String)) -> String { if case .narrator = one.who { "the narrator" } else { one.name } }

    /// The chapters, and below them their scenes where there is room.
    private func headings(_ accent: NSColor) -> [BoardThing] {
        var things: [BoardThing] = [], drawnTo = -CGFloat.infinity, last: SectionID?, wasLoose = false
        let numbers = session.project.sectionNumbers, inset = min(layout.step / 2 - 6, 32)
        for (index, stop) in cast.stops.enumerated() {
            let left = layout.x[index] - max(inset, 4)
            let isNew = stop.isLoose ? !wasLoose : stop.section != last
            (last, wasLoose) = (stop.section, stop.isLoose)
            if isNew {
                let end = stop.isLoose ? cast.stops.count - 1 : cast.stops.indices[index...].prefix { cast.stops[$0].section == stop.section }.last ?? index
                let room = layout.x[end] + layout.step - 38 - left, name = stop.isLoose ? "Not placed" : chapter(stop.section)
                // A name that doesn't fit over two lines is its number.
                let short = numbers[stop.section].map(String.init)
                let text = stop.isLoose || room >= 64 && ScenesDrawing.width(name, .chapter) < room * 1.9 ? name : short ?? name
                let width = min(ScenesDrawing.width(text, .chapter) + 2, max(room, text == short ? 40 : stop.isLoose ? 80 : 40))
                if left >= drawnTo {
                    things.append(BoardThing(BoardID("heading \(stop.id)"), frame: CGRect(x: left, y: 0, width: width, height: 32), .drawing(ScenesDrawing.words(text, .chapter, accent: accent)), isFixed: true))
                    drawnTo = left + width + 6
                }
            }
            guard layout.showsTitles else { continue }
            if !stop.title.isEmpty {
                things.append(BoardThing(BoardID("title \(stop.id)"), frame: CGRect(x: left, y: 36, width: layout.step - 8, height: 42), .drawing(ScenesDrawing.words(stop.title, .scene, accent: accent)), isFixed: true))
            }
            if let time = stop.time {
                things.append(BoardThing(BoardID("time \(stop.id)"), frame: CGRect(x: left, y: 80, width: layout.step - 4, height: 28), .drawing(ScenesDrawing.words(time, .time, accent: accent)), isFixed: true))
            }
        }
        return things
    }

    /// Shows the names where the cards are out of sight.
    private func placeNames() {
        let safe = board.safeAreaInsets
        edge.show(at: cast.rows.indices.map { row in
            guard let place = board.place(of: id(of: cast.rows[row].who)) else { return nil }
            return place.maxX < safe.left + 24 ? place.midY : nil
        }, left: safe.left + 12, top: safe.top)
    }

    /// Shows somebody who is there, with a ring around them.
    public func reveal(_ one: ItemID) {
        guard let now = reader.reading.map({ BoardID($0.current(one).uuid) }), rows[now] != nil else { return }
        pick(now)
        board.reveal(now)
    }

    private func pick(_ id: BoardID) {
        board.picked = [id]
        board(board, didPick: [id])
    }

    // MARK: What the hand does

    public func boardDidLook(_ board: BoardView) { placeNames() }

    public func board(_ board: BoardView, mayMove things: Set<BoardID>) -> Bool { false }

    public func board(_ board: BoardView, didPick picked: Set<BoardID>) {
        if picked.count == 1, let id = picked.first {
            if let row = rows[id] ?? lines[id]?.row { followed = cast.rows[row].who } else if let stop = stops[id] {
                // Along a line the others stay back.
                if let one = followed, !cast.stops[stop].who.contains(one) { followed = nil }
            }
        } else {
            followed = nil
        }
        show()
    }

    public func board(_ board: BoardView, didClick id: BoardID) {
        // A click on a line follows it. Where it is broken it says more.
        if let line = lines[id], line.piece.kind == .there { return }
        open(id)
    }

    public func board(_ board: BoardView, asksToOpen id: BoardID) { open(id) }

    private func open(_ id: BoardID) {
        let id = current(id)
        if id == Self.more {
            if cast.others.count == 1 { return bringOut(cast.others[0].who) }
            guard let rect = board.place(of: id) else { return }
            return showMenu(menuOfOthers(), CGPoint(x: rect.minX, y: rect.maxY + 4))
        }
        if let row = rows[id], case .item(let person) = cast.rows[row].who { return onOpenCard(person) }
        openWords(of: id)
    }

    /// Whoever has no line yet can have one.
    func menuOfOthers() -> NSMenu {
        let menu = NSMenu()
        menu.items = cast.others.map { one in
            .doing("\(one.name), in \(SharedScenes.counted(cast.scenes.count(one.who)))") { [weak self] in self?.bringOut(one.who) }
        }
        return menu
    }

    private func bringOut(_ one: Who) {
        brought.append(one)
        refresh()
        let id = id(of: one)
        guard rows[id] != nil else { return }
        pick(id)
        board.reveal(id)
    }

    /// The words of the book that say who is there.
    func openWords(of id: BoardID) {
        guard let paper = paper(for: id), let rect = board.place(of: id)?.intersection(board.bounds), !rect.isNull else { return }
        panel.open(paper, .beside(rect, of: board, .maxY))
    }

    func paper(for id: BoardID) -> TiePaper? {
        let id = current(id)
        var heading: TiePaper.Heading, parts: [TiePaper.Part]
        if let index = stops[id] {
            let stop = cast.stops[index], name = stop.isLoose ? "Not placed" : chapter(stop.section)
            heading = stop.title.isEmpty ? .init(name) : .init(stop.title, name)
            // In the order they come, and only with the words that bring them in.
            parts = stop.who.compactMap { one in
                guard let reading = reader.reading, let words = stop.words[one]?.first else { return nil }
                return TiePaper.Part(sentence: ScenesCast.name(one, reading), places: [quote(words, in: "")].compactMap(\.self))
            }
        } else if let (row, piece) = lines[id] {
            let one = cast.rows[row].who
            heading = .init(cast.rows[row].name, { if case .away(let count) = piece.kind { "Away for \(cast.counted(count))" } else { cast.scenes.said(one) ?? "" } }())
            func part(_ title: String, _ words: Passage?, _ index: Int) -> TiePaper.Part? {
                words.flatMap { quote($0, in: place(index)) }.map { TiePaper.Part(sentence: title, places: [$0]) }
            }
            let isAway = piece.kind != .there
            parts = [
                part(isAway ? "Last seen" : "First seen", (isAway ? cast.stops[piece.from].words[one]?.last : cast.stops[piece.from].words[one]?.first), piece.from),
                piece.from == piece.to ? nil : part(isAway ? "Back again" : "Last seen", (isAway ? cast.stops[piece.to].words[one]?.first : cast.stops[piece.to].words[one]?.last), piece.to),
            ].compactMap(\.self)
        } else if let row = rows[id], let first = cast.stops.firstIndex(where: { $0.who.contains(cast.rows[row].who) }) {
            heading = .init(cast.rows[row].name)
            parts = [cast.stops[first].words[cast.rows[row].who]?.first.flatMap { quote($0, in: place(first)) }.map { TiePaper.Part(sentence: "First seen", places: [$0]) }].compactMap(\.self)
        } else {
            return nil
        }
        return TiePaper(parts, heading: heading) { [weak self] place in
            self?.panel.close()
            self?.onGo(place.passage, place.section)
        }
    }

    private func quote(_ words: Passage, in chapter: String) -> TiePaper.Place? {
        let now = reader.place(of: words)
        guard let section = now.section, let passage = now.passage, let sentence = reader.reading?.sentence(around: words) else { return nil }
        return TiePaper.Place(sentence: sentence, chapter: chapter, passage: passage, section: section)
    }

    public func board(_ board: BoardView, menuFor picked: Set<BoardID>, at place: CGPoint) -> NSMenu? {
        let menu = NSMenu()
        if picked.count == 1, let id = picked.first {
            if id == Self.more { return cast.others.count > 1 ? menuOfOthers() : nil }
            if let row = rows[id] {
                if case .item = cast.rows[row].who { menu.items = [.doing("Open the card") { [weak self] in self?.open(id) }] }
            } else if let stop = stops[id].map({ cast.stops[$0] }) {
                menu.items = [.doing("Show the words") { [weak self] in self?.openWords(of: id) }]
                if let words = stop.who.lazy.compactMap({ stop.words[$0]?.first }).first {
                    menu.items.append(.doing(cast.isByChapter && !stop.isLoose ? "Go to this chapter" : "Go to this scene") { [weak self] in self?.go(to: words) })
                }
            } else if lines[id] != nil {
                menu.items = [.doing("Show the words") { [weak self] in self?.openWords(of: id) }]
            }
        } else if picked.isEmpty, !cast.rows.isEmpty {
            menu.items = [
                .doing("Show everything") { [weak self] in self?.board.zoomToFit(nil) }, .doing("Actual size") { [weak self] in self?.board.zoomToActualSize(nil) },
            ]
            if cast.isLong { menu.items += [.separator(), .doing(showsScenes ? "Show chapters" : "Show scenes") { [weak self] in self?.turn() }] }
        }
        return menu.items.isEmpty ? nil : menu
    }

    private func go(to words: Passage) {
        let now = reader.place(of: words)
        guard let passage = now.passage, let section = now.section else { return NSSound.beep() }
        onGo(passage, section)
    }

    /// Between the chapters and the scenes of a long book.
    func turn() {
        showsScenes.toggle()
        board.picked = []
        followed = nil
        refresh()
        board.lookFromTheBeginning()
    }

    // MARK: Around with the keyboard

    /// Up and down through the people, along a line from stop to stop.
    public func board(_ board: BoardView, goesFrom id: BoardID?, _ way: BoardWay) -> BoardStep? {
        guard !cast.rows.isEmpty else { return .stay }
        func card(_ row: Int) -> BoardStep { .to(self.id(of: cast.rows[row].who)) }
        guard let id else { return card(0) }
        if id == Self.more { return way == .up ? card(cast.rows.count - 1) : .stay }
        func isHere(_ index: Int, _ row: Int?) -> Bool { row.map { cast.stops[index].who.contains(cast.rows[$0].who) } ?? (layout.frame(of: index) != nil) }
        if let row = rows[id] ?? lines[id]?.row {
            switch way {
            case .up: return row > 0 ? card(row - 1) : .stay
            case .down: return row + 1 < cast.rows.count ? card(row + 1) : cast.others.isEmpty ? .stay : .to(Self.more)
            case .left: return rows[id] == nil ? card(row) : .stay
            case .right:
                let start = lines[id]?.piece.from ?? 0
                return cast.stops.indices.first { $0 >= start && isHere($0, row) }.map { .to(cast.stops[$0].id) } ?? .stay
            }
        }
        guard let index = stops[id] else { return .stay }
        let row = followed.flatMap { rows[self.id(of: $0)] }, here = cast.stops[index].who.compactMap { rows[self.id(of: $0)] }.sorted()
        switch way {
        case .right: return cast.stops.indices.first { $0 > index && isHere($0, row) }.map { .to(cast.stops[$0].id) } ?? .stay
        case .left: return cast.stops.indices.last { $0 < index && isHere($0, row) }.map { .to(cast.stops[$0].id) } ?? (row ?? here.first).map(card) ?? .stay
        case .up: return here.first.map(card) ?? .stay
        case .down: return here.last.map(card) ?? .stay
        }
    }
}

/// What the middle of the board says while it is empty.
final class EmptyWords: NSStackView {
    let title: String

    init(_ title: String, _ line: String) {
        self.title = title
        super.init(frame: .zero)
        let head = NSTextField(labelWithString: title), below = NSTextField(wrappingLabelWithString: line)
        head.font = .systemFont(ofSize: 17, weight: .semibold)
        below.font = .preferredFont(forTextStyle: .body)
        below.textColor = RowLook.quiet
        below.alignment = .center
        below.isSelectable = false
        below.preferredMaxLayoutWidth = 320
        orientation = .vertical
        spacing = 6
        addArrangedSubview(head)
        addArrangedSubview(below)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}
