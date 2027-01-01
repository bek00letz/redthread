import AppKit
import BoardSurface
import PeopleBoard
import ProjectEditor
import ProjectModel
import ProjectSession
import StoryReading

/// The whole book as one picture: its chapters as tall as they are long, and beside them the storylines the author follows. It draws
/// itself from the book and needs no reading. The author only says which scenes a storyline is in, and where it comes out.
public final class StorylinesController: NSViewController, InPlaceOfPage, BoardOwner {
    public let board = BoardView()
    private let session: ProjectSession, reader: BookReader?

    /// The author is done here and goes back to the page.
    public var onLeave: () -> Void = {}
    /// The author wants to go to this scene or chapter.
    public var onOpen: (ContentsItem.ID) -> Void = { _ in }

    private(set) var book = StorylinesBook.nothing
    private(set) var layout = StorylinesLayout.nothing
    private var isShown = false
    /// What the author chose for a long book, as long as the board is open.
    private(set) var wantsNames: Bool?
    /// The storylines from left to right. They keep their places while the board is open, so that nothing moves away under the hand.
    private var order: [LabelID] = []
    /// The storyline whose scenes are being chosen. The others step back.
    private(set) var followed: LabelID?
    /// The scene that is picked, or whose dot is.
    private(set) var here: ContentsItem.ID?
    /// Somebody clicked on a dot only to see its storyline. That changes nothing.
    private var isOnlyLooking = false
    /// The second click of a double one isn't another choice.
    private var chose: (id: BoardID, at: TimeInterval)?
    private var contents: Contents?, counts: WordCounts?, times: [Subject: String] = [:]
    private let counter = WordCounter()
    private(set) var counting: Task<Void, Never>?
    private var room = CGSize.zero
    private let top = NamesAtTop()
    private(set) var field: StorylineField?, naming: BoardID?

    private static let new: BoardID = "new", end: BoardID = "end"

    private enum Part: Equatable { case line(Int), stop(Int), cell(Int, Int), new, end }
    private var parts: [BoardID: Part] = [:]

    /// - Parameter reader: only for what the book says about time.
    public init(_ session: ProjectSession, _ reader: BookReader?) {
        (self.session, self.reader) = (session, reader)
        super.init(nibName: nil, bundle: nil)
        session.observe(self) { [weak self] _ in self?.bookChanged() }
        reader?.observe(self) { [weak self] in if $0 == .reading { self?.wasRead() } }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    public override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 760, height: 700))
        for part in [board, top] as [NSView] {
            part.frame = view.bounds
            part.autoresizingMask = [.width, .height]
            view.addSubview(part)
        }
        board.owner = self
        board.leastAtFirst = 0.75
        board.look.accent = PageColor.line
        board.setAccessibilityLabel("Storylines")
        board.setAccessibilityIdentifier("StorylinesBoard")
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
        wasRead()
        bookChanged()
        board.open(at: session.memory.storylines.map { BoardViewport(center: CGPoint(x: $0.x, y: $0.y), zoom: $0.zoom) })
    }

    func disappear() {
        guard isShown else { return }
        endNaming(keeps: true)
        rememberPlace()
        isShown = false
    }

    /// The author left the board. Whatever was picked is let go of, so that a day later one Escape leads back to the page.
    public func closed() {
        board.picked = []
        (followed, here, order) = (nil, nil, [])
        // Where they looked among the names is nowhere without them.
        if wantsNames != nil { (wantsNames, session.memory.storylines) = (nil, nil) }
    }

    /// Where the author looks, for the next time.
    public func rememberPlace() {
        guard isShown, !book.stops.isEmpty, counts != nil else { return }
        session.memory.storylines = board.chosenViewport.map { PinboardPlace(x: $0.center.x, y: $0.center.y, zoom: $0.zoom) }
    }

    public func focus() { view.window?.makeFirstResponder(field ?? board) }
    public var placeForKeyboard: NSView? { board }

    /// Letters grow and shrink with those on the page.
    public var textSize: CGFloat = PageLook.usualSize {
        didSet {
            board.textSize = textSize / PageLook.usualSize
            top.textSize = board.textSize
            arrange()
        }
    }

    public override func keyDown(with event: NSEvent) {
        // With nothing picked there is nothing left to let go of but the board.
        if event.keyCode == 53 { onLeave() } else { super.keyDown(with: event) }
    }

    public override func viewDidLayout() {
        super.viewDidLayout()
        if seen != room { arrange() }
    }

    // MARK: The book

    /// What can be seen at 100%, without the edge the board leaves around everything.
    private var seen: CGSize {
        let safe = board.safeAreaInsets, scale = max(board.textSize, 0.1)
        return CGSize(width: max(board.bounds.width - safe.left - safe.right - 80, 40) / scale, height: max(board.bounds.height - safe.top - safe.bottom - 80, 40) / scale)
    }

    private func wasRead() {
        guard isShown else { return }
        let found = (reader?.reading?.scenes() ?? []).reduce(into: [Subject: String]()) { times, scene in
            guard let words = scene.goesBack?.quote.string else { return }
            if let id = scene.scene { times[.scene(id)] = words }
            if scene.scene == nil || session.project.sections[scene.section]?.scenes.count == 1 { times[.section(scene.section)] = words }
        }
        guard found != times else { return }
        times = found
        arrange()
    }

    /// The labels are there at once. Words are counted beside it, and what is known shows until then.
    private func bookChanged() {
        guard isShown else { return }
        if contents == nil { contents = Contents(session.project) } else { contents?.update(session.project) }
        arrange()
        guard counting == nil else { return }
        counting = Task { [weak self] in
            while let self, !Task.isCancelled {
                let project = session.project, new = await counter.count(project)
                if new != counts {
                    counts = new
                    arrange()
                }
                // They went on writing while it counted.
                guard session.project != project else { break }
            }
            self?.counting = nil
        }
    }

    private func arrange() {
        guard isShown, isViewLoaded, let counts, let contents else { return }
        book = StorylinesBook(session.project, contents, counts, times: times, order: order)
        order = book.lines.map(\.label.id)
        room = seen
        func widest(_ texts: [String], _ kind: StorylinesDrawing.Words) -> CGFloat { texts.reduce(0) { max($0, StorylinesDrawing.width($1, kind)) } }
        layout = StorylinesLayout(book, .init(
            titles: widest(book.chapters.filter { !$0.isHeading }.map(\.title), .title), scenes: widest(book.stops.map(\.title), .scene) + 8, times: widest(book.stops.compactMap(\.time), .quiet),
            names: book.lines.map { StorylinesDrawing.width($0.name, .name) + 2 }, new: StorylinesDrawing.width(newName, .action) + 2
        ), room: room, wantsNames: wantsNames)
        if let one = followed, !order.contains(one) { followed = nil }
        if let one = here, !book.stops.contains(where: { $0.item == one }) { here = nil }
        show()
    }

    private var newName: String { "New storyline…" }

    // MARK: Showing

    private func id(ofLine index: Int) -> BoardID { BoardID(book.lines[index].label.id.uuid) }
    private func id(ofStop index: Int) -> BoardID { BoardID(book.stops[index].item.subject.map { "\($0.uuid)" } ?? "") }
    private func id(_ line: Int, _ stop: Int) -> BoardID { BoardID("\(id(ofLine: line)) \(id(ofStop: stop))") }

    func cell(_ name: String, _ stop: Int) -> BoardID? { book.lines.firstIndex { $0.name == name }.map { id($0, stop) } }
    func line(_ name: String) -> BoardID? { book.lines.firstIndex { $0.name == name }.map { id(ofLine: $0) } }
    func stop(_ index: Int) -> BoardID { id(ofStop: index) }

    /// What a scene is called aloud.
    private func name(of index: Int) -> String {
        let stop = book.stops[index], chapter = book.chapters[stop.chapter]
        return stop.title.isEmpty ? chapter.name : "\(stop.title), \(stop.isLoose ? "not placed" : chapter.name)"
    }

    private func spoken(_ index: Int) -> String {
        let stop = book.stops[index], names = stop.on.sorted().map { book.lines[$0].name }
        return [
            name(of: index), stop.words == 1 ? "1 word" : "\(stop.words.formatted()) words", stop.isUnwritten ? "not written yet" : "", stop.time ?? "",
            names.isEmpty ? "" : "in " + names.formatted(.list(type: .and).locale(Locale(identifier: "en"))),
        ].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private func spoken(line index: Int) -> String {
        let line = book.lines[index], count = line.stops.count
        let end = line.end.map { "comes out in \(name(of: $0))" } ?? (count == 0 ? "" : "still open")
        return [line.name, SharedScenes.counted(count), end].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private func show() {
        guard !book.isEmpty || field != nil else {
            if board.emptyView == nil {
                board.emptyView = EmptyWords("Your book as one picture", "As soon as you write, every chapter stands here as tall as it is long. Beside them you can follow the storylines of your book.")
            }
            (parts, top.names) = ([:], [])
            return board.show(BoardContents())
        }
        let focus = followed.flatMap { one in book.lines.firstIndex { $0.label.id == one } }, row = here.flatMap { one in book.stops.firstIndex { $0.item == one } }
        func isQuiet(_ line: Int) -> Bool { focus.map { $0 != line } ?? false }
        let accent = board.look.accent
        (parts, things) = ([:], [])

        for (index, chapter) in book.chapters.enumerated() {
            decorate("block \(chapter.id)", layout.blocks[index].frame, StorylinesDrawing.chapter(chapter, layout.blocks[index], title: layout.title, words: layout.words))
        }
        if let first = layout.blocks.first {
            decorate("words", CGRect(x: layout.words.minX - 20, y: first.frame.minY - 22, width: layout.words.width + 20, height: 18), StorylinesDrawing.words("Words", .quiet, isQuiet: true, .right))
        }
        if let open = layout.open { decorate("still open", CGRect(x: layout.title.minX, y: open - 9, width: 120, height: 18), StorylinesDrawing.words("Still open", .title)) }
        if let loose = layout.loose { decorate("not placed", CGRect(x: layout.title.minX, y: loose - 2, width: 120, height: 18), StorylinesDrawing.words("Not placed", .title)) }

        // Which scene is in which, from left to right, below the dots.
        let left = (layout.x.first ?? 0) - 24
        for index in book.stops.indices {
            let lines = book.stops[index].on.sorted()
            guard let first = lines.first, let last = lines.last else { continue }
            let y = layout.y[index], gaps = book.lines.indices.filter { $0 < last && !lines.contains($0) && layout.isDrawn($0, at: y) }.map { layout.x[$0] - left - 6 }
            decorate("row \(id(ofStop: index))", CGRect(x: left + 6, y: y - 2, width: layout.x[last] - left, height: 4), StorylinesDrawing.row(
                first: layout.x[first] - left - 6, last: layout.x[last] - left - 6, gaps: gaps + lines.dropFirst().dropLast().map { layout.x[$0] - left - 6 },
                thin: min(1, layout.dot / 10), isQuiet: index != row && focus.map { !lines.contains($0) } ?? false
            ))
        }

        for index in book.lines.indices {
            let label = book.lines[index].label
            add(id(ofLine: index), .line(index), roomy(layout.tags[index], id(ofLine: index)), StorylinesDrawing.name(spoken(line: index), book.lines[index].name, label.color, isQuiet: isQuiet(index)))
        }
        if session.isEditable { add(Self.new, .new, roomy(layout.new, Self.new), StorylinesDrawing.action(newName, accent, isRaised: false)) }

        // A scene, and then its dots, as one reads.
        for (index, stop) in book.stops.enumerated() {
            add(id(ofStop: index), .stop(index), layout.slices[index], StorylinesDrawing.stop(spoken(index), layout.showsNames && !stop.title.isEmpty ? stop.title : nil, time: stop.time, isUnwritten: stop.isUnwritten))
            for line in book.lines.indices {
                let isOn = stop.on.contains(line), label = book.lines[line].label
                guard isOn || session.isEditable && (line == focus || index == row) else { continue }
                let isEnd = book.lines[line].end == index, size: CGFloat = max(layout.dot, 8) + 8, place = layout.cell(line, index)
                let words = "\(name(of: index)), \(isOn ? "in" : "not in") \(label.name.string)\(isEnd ? ", it comes out here" : "")"
                add(id(line, index), .cell(line, index), CGRect(x: place.x - size / 2, y: place.y - size / 2, width: size, height: size), StorylinesDrawing.dot(
                    words, isEnd ? .end : isOn ? .on : .ring, label.color, size: layout.dot, isQuiet: isQuiet(line) && index != row
                ))
                guard line == focus, index == row, isOn, session.isEditable else { continue }
                let text = isEnd ? "It is still open" : "It comes out here", width = StorylinesDrawing.width(text, .action) + 24
                pill = (CGRect(x: place.x + 14, y: place.y - 12, width: width, height: 24), StorylinesDrawing.action(text, accent, isRaised: true))
            }
        }
        if let row, !layout.showsNames, !book.stops[row].title.isEmpty, let end = layout.blocks.first?.frame.maxX {
            let text = book.stops[row].title, width = min(StorylinesDrawing.width(text, .scene) + 18, end - 8)
            decorate("called", CGRect(x: end - width - 4, y: layout.y[row] - 11, width: width, height: 22), StorylinesDrawing.called(text))
        }
        // Over everything it lies on.
        if let pill { add(Self.end, .end, pill.0, pill.1) }
        pill = nil
        if let open = layout.open {
            for (index, line) in book.lines.enumerated() where layout.runs[index].last?.piece == .open {
                decorate("open \(id(ofLine: index))", CGRect(x: layout.x[index] - 10, y: open - 10, width: 20, height: 20), StorylinesDrawing.dot("", .open, line.label.color, size: layout.dot, isQuiet: isQuiet(index)))
            }
        }

        var contents = BoardContents(things: things, threads: book.lines.indices.sorted { !isQuiet($0) ? false : isQuiet($1) ? $0 < $1 : true }.flatMap { threads($0, isQuiet: isQuiet($0)) })
        contents.isInOrder = true
        things = []
        board.show(contents)
        top.names = book.lines.map { .init(text: $0.name, color: StorylinesDrawing.color($0.label.color, .words)) }
        placeNames()
    }

    /// A name that is being written has room for more than it says.
    private func roomy(_ frame: CGRect, _ id: BoardID) -> CGRect {
        guard naming == id else { return frame }
        // Never past what is there already, or the whole board would make room for it.
        let width = max(frame.width, 232)
        return CGRect(x: max(0, min(frame.minX, layout.right - width)), y: frame.minY, width: width, height: frame.height)
    }

    private var things: [BoardThing] = [], pill: (CGRect, BoardDrawing)?

    private func add(_ id: BoardID, _ part: Part, _ frame: CGRect, _ drawing: BoardDrawing) {
        parts[id] = part
        things.append(BoardThing(id, frame: frame, .drawing(drawing), isFixed: true))
    }

    private func decorate(_ id: String, _ frame: CGRect, _ drawing: BoardDrawing) { things.append(BoardThing(BoardID(id), frame: frame, .drawing(drawing), isFixed: true)) }

    private func threads(_ index: Int, isQuiet: Bool) -> [BoardThread] {
        let line = book.lines[index], x = layout.x[index], color = BoardThread.Style.Color.own(StorylinesDrawing.color(line.label.color, isQuiet ? .quiet : .line))
        return layout.runs[index].enumerated().map { number, run in
            let from = CGPoint(x: x, y: run.from), to = CGPoint(x: x, y: run.to), middle = CGPoint(x: x, y: (run.from + run.to) / 2), thin = min(1, layout.dot / 10)
            let (width, isDashed): (CGFloat, Bool) = switch run.piece {
            case .stem: (1, false)
            case .there: (4 * thin, false)
            case .away, .open: (2 * thin, true)
            }
            let words = switch run.piece {
            case .stem: line.name
            case .there: "\(line.name), \(run.stops.map { "\(name(of: $0.lowerBound)) to \(name(of: $0.upperBound))" } ?? "")"
            case .away(let count): "\(line.name), away for \(SharedScenes.counted(count))"
            case .open: "\(line.name), still open"
            }
            return BoardThread(BoardID("way \(id(ofLine: index)) \(number)"), from: .loose(from), to: .loose(to), shape: .straight, style: .init(color, width: width, isDashed: isDashed), name: words, way: [middle])
        }
    }

    /// The names of the lines, at the top while they are out of sight.
    private func placeNames() {
        let safe = board.safeAreaInsets, zoom = board.viewport.zoom
        top.show(at: book.lines.indices.map { index in
            guard let tag = board.place(of: id(ofLine: index)) else { return nil }
            return tag.maxY < safe.top + 8 ? tag.minX + 6 * zoom : nil
        }, step: layout.step * zoom, top: safe.top + 6, left: safe.left)
    }

    // MARK: What the hand does

    public func boardDidLook(_ board: BoardView) { placeNames() }

    public func board(_ board: BoardView, mayMove things: Set<BoardID>) -> Bool { false }

    public func board(_ board: BoardView, didPick picked: Set<BoardID>) {
        isOnlyLooking = false
        let one = picked.count == 1 ? picked.first : nil
        switch one.flatMap({ parts[$0] }) {
        case .line(let line): (followed, here) = (book.lines[line].label.id, nil)
        case .stop(let stop): (followed, here) = (nil, book.stops[stop].item)
        case .cell(let line, let stop):
            let label = book.lines[line].label.id, item = book.stops[stop].item
            // Where the scenes of a storyline, or the storylines of a scene, are being chosen, a click chooses.
            isOnlyLooking = followed != label && here != item
            (followed, here) = (label, item)
        case .end: return
        case .new, nil:
            // A line is its storyline.
            if let one, let line = book.lines.indices.first(where: { one.name.hasPrefix("way \(id(ofLine: $0)) ") }) {
                (followed, here) = (book.lines[line].label.id, nil)
            } else {
                (followed, here) = (nil, nil)
            }
        }
        show()
    }

    public func board(_ board: BoardView, didClick id: BoardID) {
        switch parts[id] {
        case .cell:
            let only = isOnlyLooking
            isOnlyLooking = false
            chose = (id, ProcessInfo.processInfo.systemUptime)
            if !only { act(on: id) }
        case .new, .end: act(on: id)
        default: break
        }
    }

    public func board(_ board: BoardView, asksToOpen id: BoardID) {
        if let chose, chose.id == id, ProcessInfo.processInfo.systemUptime - chose.at < NSEvent.doubleClickInterval { return self.chose = nil }
        act(on: id)
    }

    /// What Return does, and a click where there is only one thing to do.
    private func act(on id: BoardID) {
        switch parts[id] {
        case .line(let line): startNaming(line)
        case .stop(let stop): onOpen(book.stops[stop].item)
        case .cell(let line, let stop): turn(line, stop)
        case .new: startNaming(nil)
        case .end: turnEnd()
        case nil: break
        }
    }

    public func board(_ board: BoardView, asksToRemove picked: Set<BoardID>) {
        guard picked.count == 1, let id = picked.first else { return NSSound.beep() }
        switch parts[id] {
        case .cell(let line, let stop) where book.stops[stop].on.contains(line): turn(line, stop)
        case .line(let line): putAside(line)
        default: NSSound.beep()
        }
    }

    private func attempt(_ act: () throws -> Void) { do { try act() } catch { NSSound.beep() } }

    /// Puts a scene on a storyline, or takes it off.
    private func turn(_ line: Int, _ stop: Int) {
        let item = book.stops[stop].item, label = book.lines[line].label.id, isOn = !book.stops[stop].on.contains(line)
        guard session.canChange(item) else { return NSSound.beep() }
        attempt { try session.setStoryline(label, isOn, of: [item]) }
        say("\(name(of: stop)), \(isOn ? "in" : "not in") \(session.project.labels.first { $0.id == label }?.name.string ?? "")")
    }

    /// Where the storyline that is picked comes out, or that it doesn't yet.
    private func turnEnd() {
        guard let label = followed, let item = here, let line = book.lines.firstIndex(where: { $0.label.id == label }), let stop = book.stops.firstIndex(where: { $0.item == item }) else { return }
        setEnd(line, stop)
    }

    private func setEnd(_ line: Int, _ stop: Int) {
        let item = book.stops[stop].item, label = book.lines[line].label, isEnd = book.lines[line].end == stop
        guard session.canChange(item) else { return NSSound.beep() }
        attempt { try session.setEnd(of: label.id, isEnd ? nil : item) }
        say(isEnd ? "\(label.name.string) is still open" : "\(label.name.string) comes out here")
        guard let line = book.lines.firstIndex(where: { $0.label.id == label.id }), let stop = book.stops.firstIndex(where: { $0.item == item }) else { return }
        // The dot has the keyboard again.
        board.picked = [id(line, stop)]
    }

    private func say(_ words: String) {
        guard let window = view.window else { return }
        NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [.announcement: words, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    /// Nothing is lost by this: a label that is in use stays a label.
    private func putAside(_ line: Int) {
        guard session.isEditable else { return NSSound.beep() }
        let label = book.lines[line].label.id, isUsed = !book.lines[line].stops.isEmpty
        attempt { if isUsed { try session.setIsStoryline(label, false) } else { try session.removeLabel(label) } }
        board.picked = []
        (followed, here) = (nil, nil)
        show()
    }

    // MARK: Names

    /// - Parameter line: nil for a new one.
    func startNaming(_ line: Int?) {
        guard session.isEditable else { return NSSound.beep() }
        endNaming(keeps: true)
        let id = line.map { self.id(ofLine: $0) } ?? Self.new, label = line.map { book.lines[$0].label.id }
        let field = StorylineField(line.map { book.lines[$0].name } ?? "", placeholder: "What is it about?")
        field.onEnd = { [weak self, weak field] keeps in
            guard let self, let field, self.field === field else { return }
            finishNaming(label, keeps ? field.stringValue : nil)
        }
        (self.field, naming) = (field, id)
        show()
        board.reveal(id)
        board.work(on: id, with: field)
        view.window?.makeFirstResponder(field)
    }

    func endNaming(keeps: Bool) { field?.onEnd(keeps) }

    private func finishNaming(_ label: LabelID?, _ name: String?) {
        (field, naming) = (nil, nil)
        board.endWork()
        guard let name else { return show() }
        var new = label
        attempt {
            if let label { if session.project.labels.first(where: { $0.id == label })?.name.string != name { try session.renameLabel(label, to: name) } } else {
                new = try session.addStoryline(named: name, Pastel.forNew(beside: session.project.labels))
            }
        }
        // Its scenes can be chosen at once.
        guard let new, let line = book.lines.firstIndex(where: { $0.label.id == new }) else { return show() }
        board.picked = [id(ofLine: line)]
        (followed, here) = (new, nil)
        show()
        if label == nil { board.reveal(id(ofLine: line)) }
    }

    // MARK: Menus

    public func board(_ board: BoardView, menuFor picked: Set<BoardID>, at place: CGPoint) -> NSMenu? {
        let menu = NSMenu()
        guard picked.count <= 1 else { return nil }
        switch picked.first.flatMap({ parts[$0] }) {
        case .line(let line): menu.items = items(forLine: line)
        case .stop(let stop): menu.items = [goTo(stop)] + (session.isEditable ? storylines(of: stop) : [])
        case .cell(let line, let stop):
            let isOn = book.stops[stop].on.contains(line), isEnd = book.lines[line].end == stop
            if session.isEditable {
                menu.items = [.doing(isOn ? "Take off “\(book.lines[line].name)”" : "Add to “\(book.lines[line].name)”") { [weak self] in self?.turn(line, stop) }]
                menu.items.append(.doing(isEnd ? "It is still open" : "It comes out here") { [weak self] in self?.setEnd(line, stop) })
                menu.items.append(.separator())
            }
            menu.items.append(goTo(stop))
        case .new, .end: return nil
        case nil:
            guard picked.isEmpty, !book.isEmpty else { return nil }
            if session.isEditable {
                menu.items = [.doing(newName) { [weak self] in self?.startNaming(nil) }]
                let others = session.project.labels.filter { one in !book.lines.contains { $0.label.id == one.id } }
                func bring(_ label: SceneLabel, _ title: String) -> NSMenuItem { .doing(title) { [weak self] in self?.bring(label.id) } }
                if others.count == 1 { menu.items.append(bring(others[0], "Show the label “\(others[0].name.string)”")) } else if !others.isEmpty {
                    let item = NSMenuItem(title: "Show a label", action: nil, keyEquivalent: "")
                    item.submenu = NSMenu(title: item.title)
                    item.submenu?.items = others.map { bring($0, $0.name.string) }
                    menu.items.append(item)
                }
                menu.items.append(.separator())
            }
            if book.hasScenes, layout.isLong || wantsNames != nil || !layout.showsNames {
                menu.items.append(.doing(layout.showsNames ? "Hide the names of scenes" : "Show the names of scenes") { [weak self] in self?.turnNames() })
            }
            menu.items += [
                .doing("Show everything") { [weak self] in self?.board.zoomToFit(nil) }, .doing("Actual size") { [weak self] in self?.board.zoomToActualSize(nil) },
            ]
        }
        return menu
    }

    private func goTo(_ stop: Int) -> NSMenuItem {
        .doing(book.stops[stop].title.isEmpty ? "Go to this chapter" : "Go to this scene") { [weak self] in self.map { $0.onOpen($0.book.stops[stop].item) } }
    }

    private func storylines(of stop: Int) -> [NSMenuItem] {
        guard !book.lines.isEmpty else { return [] }
        return [.sectionHeader(title: "Storylines")] + book.lines.enumerated().map { index, line in
            .doing(line.name, isChosen: book.stops[stop].on.contains(index)) { [weak self] in self?.turn(index, stop) }
        }
    }

    private func items(forLine line: Int) -> [NSMenuItem] {
        guard session.isEditable else { return [] }
        let label = book.lines[line].label, color = NSMenuItem(title: "Colour", action: nil, keyEquivalent: "")
        color.submenu = NSMenu(title: color.title)
        color.submenu?.items = Pastel.allCases.map { pastel in
            let item = NSMenuItem.doing(pastel.name, isChosen: label.color == pastel.choice) { [weak self] in self?.attempt { try self?.session.colorLabel(label.id, pastel.choice) } }
            // The system draws it when it needs it, on any thread.
            let shown = StorylinesDrawing.color(pastel.choice)
            item.image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { @Sendable rect in
                shown.setFill()
                NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
                return true
            }
            return item
        }
        let isUsed = !book.lines[line].stops.isEmpty
        return [.doing("Rename…") { [weak self] in self?.startNaming(line) }, color, .separator()]
            + (isUsed ? [.doing("Not a storyline") { [weak self] in self?.putAside(line) }] : [])
            + [.doing("Delete") { [weak self] in
                self?.attempt { try self?.session.removeLabel(label.id) }
                self?.board.picked = []
            }]
    }

    private func bring(_ label: LabelID) {
        attempt { try session.setIsStoryline(label, true) }
        guard let line = book.lines.firstIndex(where: { $0.label.id == label }) else { return }
        board.picked = [id(ofLine: line)]
        (followed, here) = (label, nil)
        show()
        board.reveal(id(ofLine: line))
    }

    func turnNames() {
        wantsNames = !layout.showsNames
        arrange()
        board.lookFromTheBeginning()
    }

    // MARK: Around with the keyboard

    /// Down the book and along a storyline, and across from a scene through the storylines.
    public func board(_ board: BoardView, goesFrom id: BoardID?, _ way: BoardWay) -> BoardStep? {
        guard !book.stops.isEmpty else { return .stay }
        func stop(_ index: Int) -> BoardStep { .to(self.id(ofStop: index)) }
        func line(_ index: Int) -> BoardStep { .to(self.id(ofLine: index)) }
        func cell(_ line: Int, _ stop: Int) -> BoardStep { .to(self.id(line, stop)) }
        let lines = book.lines.indices, stops = book.stops.indices
        switch id.flatMap({ parts[$0] }) {
        case .stop(let index):
            switch way {
            case .up: return index > 0 ? stop(index - 1) : lines.isEmpty ? session.isEditable ? .to(Self.new) : .stay : line(0)
            case .down: return index + 1 < stops.count ? stop(index + 1) : .stay
            case .right: return lines.first { shows($0, index) }.map { cell($0, index) } ?? .stay
            case .left: return .stay
            }
        case .cell(let one, let index):
            switch way {
            case .up: return stops.last { $0 < index && shows(one, $0) }.map { cell(one, $0) } ?? line(one)
            case .down: return stops.first { $0 > index && shows(one, $0) }.map { cell(one, $0) } ?? .stay
            case .right: return lines.first { $0 > one && shows($0, index) }.map { cell($0, index) } ?? .stay
            case .left: return lines.last { $0 < one && shows($0, index) }.map { cell($0, index) } ?? stop(index)
            }
        case .line(let index):
            switch way {
            case .left: return index > 0 ? line(index - 1) : stop(0)
            case .right: return index + 1 < lines.count ? line(index + 1) : session.isEditable ? .to(Self.new) : .stay
            case .down: return stops.first { shows(index, $0) }.map { cell(index, $0) } ?? .stay
            case .up: return .stay
            }
        case .new: return way == .left ? lines.last.map(line) ?? stop(0) : way == .down ? stop(0) : .stay
        case .end:
            guard let label = followed, let item = here, let one = book.lines.firstIndex(where: { $0.label.id == label }), let index = stops.first(where: { book.stops[$0].item == item }) else { return .stay }
            return cell(one, index)
        case nil: return stop(0)
        }
    }

    /// Whether there is a dot or a ring.
    private func shows(_ line: Int, _ stop: Int) -> Bool { parts[id(line, stop)] != nil }
}

/// The field a storyline is named in, where its name will stand.
final class StorylineField: NSTextField, NSTextFieldDelegate {
    /// - Parameter keeps: false after Escape.
    var onEnd: (_ keeps: Bool) -> Void = { _ in }

    init(_ name: String, placeholder: String) {
        super.init(frame: .zero)
        stringValue = name
        placeholderString = placeholder
        font = StorylinesDrawing.font(.name)
        delegate = self
        (isBordered, drawsBackground, backgroundColor) = (false, true, .textBackgroundColor)
        focusRingType = .default
        cell?.usesSingleLineMode = true
        cell?.isScrollable = true
        setAccessibilityLabel("Name of the storyline")
        setAccessibilityIdentifier("StorylineName")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard command == #selector(NSResponder.cancelOperation(_:)) else { return false }
        onEnd(false)
        return true
    }

    func controlTextDidEndEditing(_ notification: Notification) { onEnd(true) }
}

/// Which line is which, at the top, while the names are out of sight. Only to be read: the pointer goes through it, and VoiceOver has the
/// names themselves.
final class NamesAtTop: NSView {
    struct Name: Equatable { var text: String, color: NSColor }

    var names: [Name] = [] { didSet { if names != oldValue { needsDisplay = true } } }
    var textSize: CGFloat = 1 { didSet { needsDisplay = true } }
    private(set) var places: [CGFloat?] = []
    private var step: CGFloat = 0, top: CGFloat = 0, left: CGFloat = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(at places: [CGFloat?], step: CGFloat, top: CGFloat, left: CGFloat) {
        guard self.places != places || self.step != step || self.top != top || self.left != left else { return }
        (self.places, self.step, self.top, self.left) = (places, step, top, left)
        needsDisplay = true
    }

    override func draw(_ dirty: NSRect) {
        let look = BoardLook(), font = NSFont.systemFont(ofSize: 11 * textSize, weight: .semibold), height = (18 * textSize).rounded()
        // As many rows of stairs as it takes to tell them apart, and no more, because they cover the book.
        let rows = min(3, names.count), room = CGFloat(rows) * step - 6
        guard room > 30 * textSize else { return }
        for (index, (name, place)) in zip(names, places).enumerated() {
            guard let place, place > left - 20, place < bounds.maxX else { continue }
            let text = NSAttributedString(string: name.text, attributes: [.font: font, .foregroundColor: name.color]), width = min(text.size().width.rounded(.up) + 14, room, 160 * textSize)
            let box = CGRect(x: place - 7, y: top + CGFloat(index % rows) * (height + 2), width: width, height: height), shape = NSBezierPath(roundedRect: box, xRadius: height / 2, yRadius: height / 2)
            look.groundColor.withAlphaComponent(0.94).setFill()
            shape.fill()
            look.ink.withAlphaComponent(0.25).setStroke()
            shape.stroke()
            text.draw(with: CGRect(x: box.minX + 7, y: box.midY - text.size().height / 2, width: width - 13, height: height), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        }
    }
}
