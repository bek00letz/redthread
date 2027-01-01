import AppKit
import PrintedPages
import ProjectEditor
import ProjectModel
import ProjectSession

/// The book as pages in the place of the page the author writes on, as it would be printed. It is for looking: a double click on
/// a word leads to where it can be changed.
///
/// Holes stand in their brackets, as on paper. What has no place in the book yet, notes and pinned things don't appear.
public final class ReadingController: NSViewController, InPlaceOfPage {
    /// The author is done and goes back to where they wrote.
    public var onLeave: () -> Void = {}
    /// They want to change these words, or the title if there is no paragraph.
    public var onWrite: (BookPlace) -> Void = { _ in }
    /// They chose other pages.
    public var onChoose: (PageChoice) -> Void = { _ in }
    /// Something is missing on the pages, in words for the author.
    public var onMissing: (String) -> Void = { _ in }
    /// They read on, and may be in another chapter.
    public var onTurn: () -> Void = {}
    /// Where they were writing, asked each time they come.
    public var whereTheyWrote: () -> WritingPlace? = { nil }

    private let session: ProjectSession
    let typesetting: Typesetting
    private var book: PrintedPages?
    private(set) var ink: PageInk?
    /// Where to go once the pages are there.
    private var wanted: (place: BookPlace, scene: SceneID?)?
    /// The row they went to, until they turn the page. It can begin on the same pages another one ends on.
    private var chosen: (section: SectionID, scene: SceneID?, page: Int)?
    /// Where they were reading, if something else only has the window for a while.
    private var left: BookPlace?
    private(set) var isShown = false
    private var waiting: Task<Void, Never>?

    let open = OpenBookView(), whole = WholeBookView(), strip = ReadingStrip()
    let notice = ReadingNotice()
    private var isWhole = false

    public init(_ session: ProjectSession) {
        self.session = session
        typesetting = Typesetting(session)
        super.init(nibName: nil, bundle: nil)
        strip.choice = choice
        session.observe(self) { [weak self] in self?.changed(since: $0.previous) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    public override func loadView() {
        view = ReadingGround(open, whole, notice, strip)
        whole.isHidden = true
        open.onLeave = { [weak self] in self?.onLeave() }
        open.onTurn = { [weak self] in self?.turned() }
        open.onPick = { [weak self] in self?.pick($0, on: $1) }
        open.onWrite = { [weak self] page in
            guard let self, let place = book?.place(on: page) else { return NSSound.beep() }
            onWrite(place)
        }
        whole.onLeave = { [weak self] in self?.showWhole(false) }
        whole.onOpen = { [weak self] page in
            guard let self else { return }
            open.go(to: page)
            showWhole(false)
        }
        strip.back.onPress = { [weak self] in self?.onLeave() }
        strip.place.onPress = { [weak self] in if let self { showWhole(!isWhole) } }
        strip.onChoose = { [weak self] in self?.choose($0) }
        strip.onMissing = { [weak self] in self?.onMissing($0) }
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
        loadViewIfNeeded()
        (wanted, left) = (left.map { ($0, nil) }, nil)
        renew()
    }

    /// The author left. The next time they come it is from where they write.
    public func closed() {
        disappear()
        left = nil
    }

    /// Pictures and views give their memory back at once. The pages themselves stay until the author changes something, so a
    /// second look costs nothing.
    func disappear() {
        guard isShown else { return }
        left = seen
        isShown = false
        typesetting.stop()
        arrived()
        open.close()
        whole.grid.close()
        // The last to hold on to them must not be this thread.
        if let book { Typesetting.letGo(book, ink) }
        (book, ink, chosen, wanted) = (nil, nil, nil, nil)
        setWhole(false)
        strip.show(nil, nil)
        notice.say(nil)
    }

    public var placeForKeyboard: NSView? { isWhole ? whole.grid : open }
    public func focus() { view.window?.makeFirstResponder(placeForKeyboard) }

    // MARK: Which pages

    /// A book, until the author has chosen something. Looking is no choice, so nothing is kept of that.
    private var choice: PageChoice {
        let own = PageChoice(session.project)
        return session.project.pages == nil && own.script == nil ? PageChoice(.book) : own
    }

    private func choose(_ new: PageChoice) {
        strip.choice = new
        onChoose(new)
        // Nothing can be kept in a project that is only looked at.
        renew()
        focus()
    }

    private func changed(since before: Project) {
        if session.project.pages != before.pages || session.project.form != before.form { strip.choice = choice }
        guard isShown else { return typesetting.forgetIfChanged() }
        renew()
    }

    /// Shows the pages as they are now, at once if they are there.
    private func renew() {
        let design = strip.choice.design
        if let ready = typesetting.ready(design) {
            typesetting.stop()
            // Whatever brings them into sight fades already.
            if book == nil || book?.design != design { show(ready, isLate: false) }
            return
        }
        typesetting.make(design) { [weak self] in
            guard let self, isShown else { return }
            switch $0 {
            case .success(let made): show(made, isLate: true)
            case .failure: if book == nil { arrived(); notice.say(.failed) }
            }
        }
        guard book == nil, waiting == nil else { return }
        // Most books are there before anybody could read that they aren't.
        waiting = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled, let self, book == nil { notice.say(.underWay) }
        }
    }

    private func arrived() {
        waiting?.cancel()
        waiting = nil
    }

    /// - Parameter isLate: the empty ground was there before them.
    private func show(_ new: PrintedPages, isLate: Bool) {
        arrived()
        let isFirst = book == nil, before = isFirst ? nil : seen, reading = place, old = book.map { ($0, ink) }
        (book, ink) = (new, PageInk(new))
        guard let ink, !new.pages.isEmpty else {
            open.close()
            strip.show(nil, nil)
            return notice.say(.empty)
        }
        notice.say(nil)
        let written = isFirst ? writtenPage(in: new) : nil
        let page = wanted.flatMap { new.page(of: $0.place) } ?? before.flatMap { new.page(of: $0) ?? new.page(of: BookPlace(section: $0.section)) } ?? written?.page
            ?? min(isFirst ? 0 : open.pages.first ?? 0, new.pages.count - 1)
        // The same row of the sidebar as before, or the one they were writing in.
        chosen = if let wanted { (wanted.place.section, wanted.scene, page) } else if let reading { (reading.section, reading.scene, page) } else { written.map { ($0.section, $0.scene, page) } }
        wanted = nil
        open.show(new, PageImages(ink), at: page, written: written.flatMap { found in found.block.map { ($0, found.page) } })
        if isWhole { whole.grid.show(new, PageImages(ink), at: page) }
        if isFirst, isLate { open.fadeInPages() }
        if let old { Typesetting.letGo(old.0, old.1) }
    }

    /// The page with the words they were writing, or with the last ones before them if nothing is written there yet.
    private func writtenPage(in book: PrintedPages) -> (page: Int, block: BlockID?, section: SectionID, scene: SceneID?)? {
        guard let there = whereTheyWrote(), let id = SectionID(there.section), let section = session.project.sections[id] else { return nil }
        let blocks = section.blocks
        let start = book.page(of: BookPlace(section: id)).map { ($0, nil as BlockID?, id, nil as SceneID?) }
        guard let index = blocks.firstIndex(where: { $0.id.description == there.caret.block }) else { return start }
        var scene: SceneID?
        if case .scene(let own) = section.owner(of: blocks[index].id) { scene = own }
        if let page = book.page(of: BookPlace(section: id, block: blocks[index].id, range: there.caret.offset..<there.caret.offset)) { return (page, blocks[index].id, id, scene) }
        for block in blocks[..<index].reversed() {
            if let page = book.page(of: BookPlace(section: id, block: block.id, range: .max - 1 ..< .max)) { return (page, nil, id, scene) }
        }
        return start
    }

    // MARK: Where one is

    /// The first words of what they went to, or of the pages in view.
    private var seen: BookPlace? {
        guard let book else { return nil }
        let pages = open.pages
        return ([chosen?.page].compactMap(\.self).filter(pages.contains) + pages).lazy.compactMap { book.place(on: $0) }.first
    }

    /// The chapter that is being read, and the scene. Nil before the pages are there, and where there is none, as on a title
    /// page.
    public var place: (section: SectionID, scene: SceneID?)? {
        guard isShown, let book else { return nil }
        let pages = open.pages
        func isSeen(_ chapter: PrintedPages.Chapter) -> Bool { pages.contains(chapter.page) }
        if let chosen, pages.contains(chosen.page) { return (chosen.section, chosen.scene) }
        if let opens = book.chapters.first(where: isSeen) { return (opens.section, session.project.sections[opens.section]?.scenes.first?.id) }
        guard let first = pages.lazy.compactMap({ book.place(on: $0) }).first else { return nil }
        guard let block = first.block, case .scene(let scene)? = session.project.sections[first.section]?.owner(of: block) else { return (first.section, nil) }
        return (first.section, scene)
    }

    private func turned() {
        guard let book else { return }
        sayWhere(in: book)
        onTurn()
    }

    private func sayWhere(in book: PrintedPages) {
        func words(_ isShort: Bool) -> String { isWhole ? PageWords.count(of: book) : PageWords.place(of: open.pages, in: book, isShort: isShort) }
        strip.show((words(false), words(true)), book.report.losses)
    }

    /// Turns to a chapter or scene.
    /// - Returns: false if it isn't on any page: it has no place in the book, or nothing is written in it.
    public func turn(to section: SectionID, scene: SceneID? = nil) -> Bool {
        guard isShown, let own = session.project.sections[section] else { return false }
        let first = scene.flatMap { scene in own.scenes.first { $0.id == scene } }?.blocks.first { $0.length > 0 }
        let place = BookPlace(section: section, block: first?.id)
        guard let book else {
            guard !session.project.outline.sections(in: .unplaced).contains(section) else { return false }
            wanted = (place, scene)
            return true
        }
        guard let page = book.page(of: place) ?? book.page(of: BookPlace(section: section)) else { return false }
        chosen = (section, scene, page)
        if isWhole { showWhole(false) }
        open.go(to: page)
        onTurn()
        return true
    }

    /// Nil if there is none.
    public func chapter(_ change: Int) -> SectionID? {
        guard let book, let place, let index = book.chapters.firstIndex(where: { $0.section == place.section }), book.chapters.indices.contains(index + change) else { return nil }
        return book.chapters[index + change].section
    }

    private func pick(_ point: CGPoint, on page: Int) {
        guard let ink, let shown = book else { return }
        Task {
            let place = await ink.word(at: point, on: page)
            // Something may have come in between.
            guard isShown, shown.pages.count == book?.pages.count else { return }
            guard let place else { return NSSound.beep() }
            onWrite(place)
        }
    }

    // MARK: The whole book

    func showWhole(_ isWanted: Bool) {
        guard isWanted != isWhole, let book, let ink, !book.pages.isEmpty else { return }
        setWhole(isWanted)
        sayWhere(in: book)
        if isWanted {
            view.layoutSubtreeIfNeeded()
            whole.grid.show(book, PageImages(ink), at: open.pages.first ?? 0)
        } else {
            whole.grid.close()
        }
        let new: NSView = isWanted ? whole : open
        new.alphaValue = 0
        Motion.fade(new, to: 1, 0.25)
        focus()
    }

    private func setWhole(_ isWanted: Bool) {
        isWhole = isWanted
        (open.isHidden, whole.isHidden) = (isWanted, !isWanted)
        strip.offer(!isWanted)
    }

    private var pinch = 0.0

    /// Fingers that come together show the whole book, and spread over one opening they bring that one near.
    public override func magnify(with event: NSEvent) {
        if event.phase.contains(.began) { pinch = 0 }
        pinch += event.magnification
        if !isWhole, pinch < -0.2 {
            pinch = 0
            showWhole(true)
        } else if isWhole, pinch > 0.2 {
            pinch = 0
            whole.grid.open(whole.grid.openingAtPointer ?? whole.grid.chosen)
        }
    }

    public override func cancelOperation(_ sender: Any?) { if isWhole { showWhole(false) } else { onLeave() } }
}

/// The ground the pages lie on, with the strip below them.
@MainActor
final class ReadingGround: NSView {
    private let open: NSView, whole: NSView, notice: NSView, strip: ReadingStrip

    init(_ open: NSView, _ whole: NSView, _ notice: NSView, _ strip: ReadingStrip) {
        (self.open, self.whole, self.notice, self.strip) = (open, whole, notice, strip)
        super.init(frame: NSRect(x: 0, y: 0, width: 760, height: 700))
        for part in [open, whole, notice, strip] { addSubview(part) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = ReadingColor.ground.cgColor }

    override func layout() {
        super.layout()
        let low = safeAreaInsets.bottom + ReadingStrip.height
        strip.frame = NSRect(x: 0, y: bounds.height - low, width: bounds.width, height: ReadingStrip.height)
        let above = NSRect(x: 0, y: 0, width: bounds.width, height: max(bounds.height - low, 0))
        for part in [open, whole] { part.frame = above }
        let safe = safeAreaInsets, size = notice.fittingSize
        let room = NSRect(x: safe.left, y: safe.top, width: bounds.width - safe.left - safe.right, height: max(above.height - safe.top, 0))
        let width = min(size.width, max(room.width - 32, 0))
        notice.frame = NSRect(x: (room.midX - width / 2).rounded(), y: (room.minY + (room.height - size.height) * 0.42).rounded(), width: width, height: size.height)
    }
}

/// What is said while there are no pages to see.
@MainActor
final class ReadingNotice: NSStackView {
    enum Words { case underWay, empty, failed }

    private let title = NSTextField(labelWithString: ""), line = NSTextField(wrappingLabelWithString: ""), wheel = NSProgressIndicator()
    private(set) var words: Words?

    init() {
        super.init(frame: .zero)
        orientation = .vertical
        spacing = 6
        wheel.style = .spinning
        wheel.controlSize = .small
        title.font = .systemFont(ofSize: 17, weight: .semibold)
        line.font = .preferredFont(forTextStyle: .body)
        line.textColor = RowLook.quiet
        line.alignment = .center
        line.isSelectable = false
        line.preferredMaxLayoutWidth = 300
        for part in [wheel, title, line] as [NSView] { addArrangedSubview(part) }
        setCustomSpacing(12, after: wheel)
        isHidden = true
        setAccessibilityIdentifier("ReadingNotice")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func say(_ words: Words?) {
        guard words != self.words else { return }
        self.words = words
        isHidden = words == nil
        wheel.isHidden = words != .underWay
        if words == .underWay { wheel.startAnimation(nil) } else { wheel.stopAnimation(nil) }
        switch words {
        case .underWay: (title.stringValue, line.stringValue) = ("", "Setting the pages")
        case .empty: (title.stringValue, line.stringValue) = ("Nothing to read yet", "Pages appear here once a chapter has some words.")
        case .failed: (title.stringValue, line.stringValue) = ("The pages can’t be shown", "Your book is safe. Go back to writing and try again.")
        case nil: break
        }
        title.isHidden = title.stringValue.isEmpty
        superview?.needsLayout = true
        guard words != nil else { return }
        alphaValue = 0
        Motion.fade(self, to: 1, 0.25)
    }
}
