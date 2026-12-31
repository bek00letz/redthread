import AppKit
import PinboardPage
import ProjectEditor
import ProjectModel
import ProjectSession
import StoryReading

/// The pinboard in the window of a project: opening it in the page's place and going back, its row in the sidebar, and what
/// it has to know of the rest of the app. What it shows and does itself is in the package `PinboardPage`.
///
/// Nothing here happens by itself. The app puts nothing there, and takes nothing from there for the story.
final class Pinboard: PinboardGuide {
    static let name = "Pinboard", showTitle = "Show on pinboard"

    let desk: PinboardDesk
    private weak var split: ProjectSplitController?
    private let row = PinboardRow()
    private(set) var isOpen = false
    /// Made when it is opened for the first time.
    private(set) lazy var page = makePage()
    private var isMade = false
    private var session: ProjectSession { desk.session }

    init(_ session: ProjectSession) {
        desk = PinboardDesk(session, clipboard: Product.clipboardType)
    }

    func prepare(_ split: ProjectSplitController) {
        self.split = split
        desk.guide = self
        row.onPress = { [weak self] in self?.open() }
        row.isHidden = !desk.hasPins
        split.sidebar.footer.add(row)
        split.sidebar.onCarry = { [weak self] id, item in
            if let self, let subject = subject(of: id) { desk.reader.write(subject, to: item) }
        }
        split.inspector.people.onShowOnPinboard = { [weak self] in self?.show($0) }
        for pins in split.inspector.ownPins { pins.onReveal = { [weak self] in self?.open(showing: $0) } }
        for taker in split.inspector.takers { taker.onProblem = { [weak split] in split?.sayLeftBehind($0) } }
        session.observe(self) { [weak self] _ in self?.updateRow() }
        reader?.observe(self) { [weak self] _ in if let self, isOpen { page.refresh() } }
    }

    private func makePage() -> PinboardController {
        let page = PinboardController(desk)
        isMade = true
        page.textSize = textSize
        page.onLeave = { [weak self] in self?.leave() }
        page.onProblem = { [weak self] in self?.split?.sayLeftBehind($0) }
        page.mayGiveOutside = { [weak self] pins, place in
            // Every one of them hears of it, so that the one that answered before stops.
            (self?.split?.inspector.takers ?? []).map { $0.holds(pins, at: place) }.contains(true)
        }
        page.giveOutside = { [weak self] pins, place in self?.split?.inspector.takers.first { $0.holds(pins, at: place) }?.take(pins) }
        return page
    }

    var textSize = PageLook.usualSize { didSet { if isMade { page.textSize = textSize } } }

    /// There once something is pinned. While the board is open it doesn't go away under the author's hand.
    private func updateRow() {
        let isHidden = !desk.hasPins && (row.isHidden || !isOpen)
        guard row.isHidden != isHidden else { return }
        row.isHidden = isHidden
        if !isHidden { row.fadeIn() }
    }

    // MARK: Opening it, and going back

    /// - Parameter pin: what the author wants to see there.
    func open(showing pin: PinID? = nil) {
        guard let split else { return }
        if !isOpen {
            split.putAway(isPageOnly: true)
            if let pages = split.pages { split.keyboard?.setAside(pages.view) }
            isOpen = true
            split.host.cover(with: page)
            say()
        } else { page.focus() }
        if let pin { page.reveal(pin) }
    }

    /// Back to the page, for someone who wants something there. If the keyboard was on the board, it is where the author wrote
    /// from now on, and whoever wants it elsewhere can see that. In a list it stays.
    func close() { close(isToWrite: false) }

    /// Back to where the author wrote.
    func leave() { close(isToWrite: true) }

    private func close(isToWrite: Bool) {
        guard isOpen, let split else { return }
        let hadKeyboard = split.keyboard?.isIn(page.view) == true
        isOpen = false
        split.host.cover(with: nil)
        updateRow()
        say()
        // Whatever was open on the board gives it back only when the board goes.
        guard isToWrite || hadKeyboard || split.keyboard?.isIn(page.view) == true else { return }
        if let pages = split.pages, split.keyboard?.takeUp(pages.view) == true { return }
        split.focusText()
    }

    private func say() {
        row.isChosen = isOpen
        split?.sidebar.isElsewhere = isOpen
        session.attention.turned()
    }

    func rememberPlace() { if isOpen { page.rememberPlace() } }

    // MARK: Bringing somebody there

    /// What a row stands for. A heading stands for nothing.
    func subject(of row: ContentsItem.ID) -> Subject? {
        switch row {
        case .zone: nil
        case .section(let id): .section(id)
        case .scene(let id, _): .scene(id)
        }
    }

    /// A chapter whose only scene the sidebar doesn't list is meant as a whole, there and here.
    func subject(of owner: NoteOwner) -> Subject {
        switch owner {
        case .section(let id): return .section(id)
        case .scene(let id):
            guard let split, let section = session.project.section(of: owner), split.contents.item(.scene(id, in: section)) == nil else { return .scene(id) }
            return .section(section)
        }
    }

    func show(_ row: ContentsItem.ID) { if let subject = subject(of: row) { show(subject) } }

    func show(_ subject: Subject) {
        split?.editor?.finishTyping()
        do {
            guard let pin = try desk.show(subject) else { return NSSound.beep() }
            open(showing: pin)
        } catch { NSSound.beep() }
    }

    // MARK: What the board asks

    private var reader: BookReader? { split?.inspector.people.reader }

    var choices: [SubjectChoice] {
        let project = session.project, contents = Contents(project)
        func rows(_ items: [ContentsItem]) -> [Subject] { items.flatMap { [subject(of: $0.id)].compactMap(\.self) + rows($0.children) } }
        func choice(_ subject: Subject) -> SubjectChoice? { SubjectLook(subject, in: project, contents).map { SubjectChoice(subject, $0) } }
        let last = session.lastPlaces(1).first.map { subject(of: $0.id) }
        // Those the reading found, in the order of the list, and then whoever only the book has.
        let found = (reader?.reading).map { reading in reading.order.compactMap(reading.entity) } ?? []
        let people = found.compactMap { entity -> SubjectChoice? in
            guard case .known(let kind) = entity.kind else { return nil }
            let subject = Subject.item(entity.id)
            return choice(subject) ?? SubjectChoice(subject, SubjectLook(found: entity.label, subject, kind.finding, in: project))
        }
        let known = Set(people.map(\.id))
        let others = project.items.map { Subject.item($0.id) }.filter { !known.contains($0) }.compactMap(choice)
        return [last.flatMap(choice)].compactMap(\.self) + people + others + rows(contents.zones).filter { $0 != last }.compactMap(choice)
    }

    func confirm(_ subject: Subject) throws {
        let id = ItemID(subject.uuid)
        guard subject.form == .item, session.project.item(id) == nil else { return }
        guard let reader, case .known(let kind)? = reader.reading?.entity(id)?.kind else { throw AnswerProblem.wordsChanged }
        try reader.confirm(id, as: kind)
    }

    /// The one the memory took for the first name when it read the book. Nobody makes one up here.
    func firstName(of subject: Subject) -> String? {
        guard subject.form == .item, let entity = reader?.reading?.entity(ItemID(subject.uuid)), entity.kind == .known(.person) else { return nil }
        return entity.names.first { $0.judgement.reasons.contains(.firstName) }?.text
    }

    func open(_ subject: Subject) {
        guard let split else { return }
        switch subject.form {
        case .item: split.showCard(of: ItemID(subject.uuid))
        case .section: split.open(.section(SectionID(subject.uuid)), isClick: true)
        case .scene:
            let scene = SceneID(subject.uuid)
            guard let section = session.project.section(of: .scene(scene)) else { return NSSound.beep() }
            split.open(.scene(scene, in: section), isClick: true)
        default: NSSound.beep()
        }
    }

    static func showRow() -> NSMenuItem { MainMenu.item(showTitle, #selector(ProjectSplitController.showRowOnPinboard(_:))) }
}

extension ProjectSplitController {
    @objc func togglePinboard(_ sender: Any?) { if pinboard.isOpen { pinboard.leave() } else { pinboard.open() } }

    @objc func showRowOnPinboard(_ sender: Any?) {
        guard let row = (sender as? NSMenuItem)?.representedObject as? ContentsItem.ID else { return }
        pinboard.show(row)
    }

    /// Whoever leads the author to somewhere on the page calls this first. There is no other way back.
    func showPage() { pinboard.close() }

    /// Where the keyboard goes if the author wrote nowhere else, or that place is gone.
    var placeForKeyboard: NSView? { host.cover?.placeForKeyboard ?? editor?.placeToType }

    /// Beside the pinboard, where things can be dropped on it. The keyboard stays there.
    func showCard(of id: ItemID) {
        guard inspector.people.reader != nil else { return NSSound.beep() }
        inspector.show(.people)
        if !isInspectorShown { toggle(.inspector) }
        inspector.people.openCard(id)
    }

    /// Whether a command can be used now that has to do with the pinboard, or that is about a page nobody sees meanwhile. Nil
    /// for every other.
    func isPinboardCommandAvailable(_ item: any NSValidatedUserInterfaceItem) -> Bool? {
        let menuItem = item as? NSMenuItem
        switch item.action {
        case #selector(togglePinboard(_:)):
            menuItem?.state = pinboard.isOpen ? .on : .off
            return session.isEditable || pinboard.desk.hasPins
        case #selector(showRowOnPinboard(_:)): return session.isEditable
        case #selector(newScene(_:)), #selector(setAsLooseScene(_:)), #selector(jumpToSelection(_:)): return pinboard.isOpen ? false : nil
        case #selector(toggleSecondPage(_:)):
            guard pinboard.isOpen else { return nil }
            menuItem?.title = "Open second page"
            return editor != nil
        default: return nil
        }
    }
}

/// The way to the pinboard in the sidebar, looking like a row of the list.
final class PinboardRow: NSButton {
    var onPress: () -> Void = {}
    /// The board is open.
    var isChosen = false { didSet { if isChosen != oldValue { dress() } } }
    private let selection = SelectionView(), icon = NSImageView(), words = NSTextField(labelWithString: Pinboard.name)
    private var isPointedAt = false { didSet { if isPointedAt != oldValue { needsDisplay = true } } }

    init() {
        super.init(frame: .zero)
        isBordered = false
        title = ""
        target = self
        action = #selector(press)
        focusRingType = .default
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityLabel(Pinboard.name)
        setAccessibilityIdentifier("PinboardRow")
        icon.image = NSImage(systemSymbolName: "pin", accessibilityDescription: nil)
        icon.symbolConfiguration = .init(textStyle: .body)
        words.font = .preferredFont(forTextStyle: .body)
        words.lineBreakMode = .byTruncatingTail
        words.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        for part in [selection, icon, words] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            part.setAccessibilityElement(false)
            addSubview(part)
        }
        // In line with the rows of the list, whose selection keeps the same distance from the sides.
        let side = SidebarRowView.inset - SidebarFooter.inset
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 28),
            selection.leadingAnchor.constraint(equalTo: leadingAnchor, constant: side), selection.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -side),
            selection.topAnchor.constraint(equalTo: topAnchor), selection.bottomAnchor.constraint(equalTo: bottomAnchor),
            icon.centerXAnchor.constraint(equalTo: selection.leadingAnchor, constant: 16), icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            words.leadingAnchor.constraint(equalTo: selection.leadingAnchor, constant: 30), words.centerYAnchor.constraint(equalTo: centerYAnchor),
            words.trailingAnchor.constraint(lessThanOrEqualTo: selection.trailingAnchor, constant: -8),
        ])
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
        dress()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    @objc private func press() { onPress() }

    override func mouseEntered(with event: NSEvent) { isPointedAt = true }
    override func mouseExited(with event: NSEvent) { isPointedAt = false }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        dress()
    }

    /// The whole row takes the click.
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    private func dress() {
        let place: RowLook.Place = isChosen ? .chosen : .list
        let look = RowLook(.title, place, in: effectiveAppearance)
        selection.place = place
        selection.isHidden = !isChosen
        words.textColor = look.words
        icon.contentTintColor = look.sign
        setAccessibilitySelected(isChosen)
        needsDisplay = true
    }

    private var shape: NSBezierPath { NSBezierPath(roundedRect: selection.frame, xRadius: SidebarRowView.radius, yRadius: SidebarRowView.radius) }

    override func draw(_ dirty: NSRect) {
        guard !isChosen, isPointedAt || isHighlighted else { return }
        NSColor.labelColor.withAlphaComponent(isHighlighted ? 0.1 : 0.05).setFill()
        shape.fill()
    }

    override func drawFocusRingMask() { shape.fill() }
    override var focusRingMaskBounds: NSRect { selection.frame }
}
