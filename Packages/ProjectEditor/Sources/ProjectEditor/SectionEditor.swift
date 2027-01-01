import AppKit
import ProjectModel
import ProjectSession
import ProjectText
import WordFiles

/// Shows one section of an open project and lets the author write in it.
///
/// This is the boundary between the window and writing. The window calls `show`, `place` and a few commands,
/// and hears through `onMove` where the author is. All changes go to the session, and all changes come back
/// from it, whoever made them.
@MainActor
public final class SectionEditor: NSViewController, WritingViewOwner {
    public typealias Place = ProjectSession.Place

    public let session: ProjectSession
    /// The section on the page.
    public private(set) var section: SectionID
    /// The caret or the page moved, or another section is shown.
    public var onMove: () -> Void = {}
    /// Something that was pasted could not come along whole. In words for the author.
    public var onLeftBehind: (String) -> Void = { _ in }
    /// What the menu of a right click offers besides what every text has.
    public var pageMenuItems: () -> [NSMenuItem] = { [] }
    /// What a right click is most likely for, above everything else in the menu.
    public var firstMenuItems: () -> [NSMenuItem] = { [] }
    /// The app's own items for a picture that is right-clicked. One that was removed has none.
    public var pictureMenuItems: (AssetName) -> [NSMenuItem] = { _ in [] }
    /// Whether this is the page the author writes in. Two can stand side by side, and then only that one goes where Undo
    /// leads. On the other, nothing moves by itself: it shows every change, and the line being read stays where it is.
    public var isWritten: () -> Bool = { true }
    /// What sections are called when they have no title, such as "Chapter 3".
    public var nameOfSection: (SectionID) -> String = { _ in "" }

    let clipboard: Clipboard
    /// Owns the layout. A text view made by hand does not keep its storage alive.
    let storage = NSTextStorage()
    let layout: NSLayoutManager = PageLayout()
    let page: WritingView
    private let scroll = NSScrollView()
    private let titleField = PageTitle()
    private let nameLabel = NSTextField(labelWithString: "")
    private let hint = NSTextField(labelWithString: "Start writing")
    /// What the project is going to be. Only there while nothing is written yet.
    let kinds = KindRow()
    /// Whether anything was written since this page was opened.
    private var hasBegun = false
    private(set) var look: PageLook
    private(set) var shown = ShownText()

    /// What the view did to its text and the model has not heard of yet, as one replaced range.
    private var pending: (old: Range<Int>, newEnd: Int, count: Int)?
    /// What the view did since the page last matched the project, as a range of the text before.
    private var touched: Range<Int>?
    private var isShowing = false
    private var isComposingTitle = false
    /// This page is the one that changes the project, so what is being composed here goes on.
    private var isTaking = false
    private var isComposing = false
    private var isLayingOut = false
    private var isUpToDate = true
    /// What the page was last laid out for: its width, the height of its view, and how much of that is covered.
    private var laidOutFor: [CGFloat] = []
    private var held: Hold?
    /// Places the lines on this page, once the hands rest. Nil when all of them are where they belong.
    private var placing: DispatchWorkItem?
    /// The paragraphs in view, while others may wait to be placed, and whether a change reached them.
    private var seen: Range<Int>?, isSeenChanged = false
    private var selectionBefore: Range<Int>?
    /// What AppKit said it would replace.
    private var asked: Range<Int>?
    /// Where the last change left the caret. Anywhere else, the author moved it.
    private var expected: NSRange?
    /// Styles and a language chosen with no text selected. They apply to what is typed next.
    private var nextMarks: Marks? { didSet { if nextMarks != oldValue { onNextMarks() } } }
    /// Bold or italic was chosen for what is typed next. The project knows nothing of that yet.
    public var onNextMarks: () -> Void = {}
    /// Where the author was in the sections they left.
    private var visited: [SectionID: WritingPlace] = [:]
    /// The chapter this page would show if it was there. It went while the page was only read, and may come back, by an
    /// undo or when its file arrives.
    private var missed: SectionID?
    /// What was cut and added since, when an older version is on the page. Only for a session that looks, which then
    /// has the section with both texts in place of its own, so footnotes, copying and all else are about what is seen.
    public private(set) var marks: MarkedSection?

    public func show(_ marks: MarkedSection?) {
        guard session.isOnlyLooking, marks != self.marks else { return }
        let before = isViewLoaded ? place : nil
        self.marks = marks
        session.look(atBoth: marks)
        guard isViewLoaded else { return }
        update()
        layOutPage()
        // The words come and go around the line that is being read.
        show(section, at: before)
    }
    /// Other words in the place of some, while the author judges them (`TryingWords.swift`).
    var trial: Trial?
    /// The author went on with the page, so it has their own words again.
    public var onTryingEnded: () -> Void = {}
    /// The words that were found, while the author looks for something.
    var foundMarks = FoundMarks()
    /// What a search selected. The author didn't, so it isn't selected again when they come back.
    var foundSelection: NSRange?
    /// Where the author last wrote, while they only look at something (`Looking.swift`).
    var home: WritingPlace?
    let pictures: PictureShelf?
    /// The footnote that is open.
    private(set) var note: NoteEditor?
    /// The one before, for the click that may have closed it.
    private var closedNote: (id: FootnoteID, panel: SmallPanel)?
    /// How many footnotes each section has. Counted again only for a section that changed.
    private var noteCounts: [SectionID: (section: ProjectSection, count: Int)] = [:]

    public init(session: ProjectSession, section: SectionID, clipboard: Clipboard, textSize: CGFloat = PageLook.usualSize) {
        self.session = session
        self.section = section
        self.clipboard = clipboard
        look = PageLook(size: textSize, form: session.project.form)
        pictures = PictureShelf { [weak session] in
            guard let package = session?.packageOfPictures else { return { _ in throw CocoaError(.fileNoSuchFile) } }
            return { try package.picture($0) }
        }
        pictures?.isRemoved = { [weak session] in session?.packageOfPictures.isRemoved($0) == true }
        let container = NSTextContainer(size: NSSize(width: 600, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.widthTracksTextView = false
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        page = WritingView(frame: NSRect(x: 0, y: 0, width: 600, height: 400), textContainer: container)
        super.init(nibName: nil, bundle: nil)
        layout.delegate = CapitalShapes.shared
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    // MARK: Building the page

    public override func loadView() {
        scroll.frame = NSRect(x: 0, y: 0, width: 700, height: 600)
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = true
        scroll.backgroundColor = .textBackgroundColor

        page.owner = self
        page.delegate = self
        storage.delegate = self
        page.autoresizingMask = [.width]
        page.isVerticallyResizable = true
        page.isHorizontallyResizable = false
        page.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        page.backgroundColor = .textBackgroundColor
        page.insertionPointColor = PageColor.line
        page.isRichText = true
        page.importsGraphics = false
        page.usesFontPanel = false
        page.usesRuler = false
        page.usesFindBar = false
        // Undo belongs to the project. The view's own would not know about identities, notes or other chapters.
        page.allowsUndo = false
        page.isEditable = session.isEditable
        page.isAutomaticLinkDetectionEnabled = false
        page.isAutomaticDataDetectionEnabled = false
        page.checks(for: session)
        // The app never writes for the author.
        page.writingToolsBehavior = .none
        page.inlinePredictionType = .no

        titleField.delegate = self
        titleField.isEditable = session.isEditable
        titleField.isSelectable = true
        nameLabel.textColor = .secondaryLabelColor
        nameLabel.isSpoken = false
        hint.textColor = .placeholderTextColor
        hint.isSpoken = false
        kinds.isHidden = true
        kinds.wantsLayer = true
        for view in [titleField, nameLabel, hint] as [NSView] { page.put(view, above: true) }
        page.put(kinds, above: false)
        titleField.onKeyboard = { [weak self] in self?.stay() }

        scroll.documentView = page
        page.frame.size = scroll.contentSize
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(pageDidScroll), name: NSView.boundsDidChangeNotification, object: scroll.contentView
        )
        view = scroll

        session.observe(self) { [weak self] change in self?.projectDidChange(change) }
        session.beforeChanges(self) { [weak self] in self?.finishForOthers() }
        pictures?.onArrival = { [weak self] in self?.pictureArrived($0) }
        dress()
        fill()
    }

    @objc private func pageDidScroll() {
        placeLines()
        followTitle()
        if !isLayingOut { onMove() }
    }

    /// Which of two pages this is, for someone who can't see them, such as "left page". Empty for the only one.
    public var side = "" { didSet { if side != oldValue, isViewLoaded { updateTitle() } } }

    private func dress() {
        titleField.dress((look.size * 1.75).rounded(), least: look.size)
        nameLabel.font = .systemFont(ofSize: max(11, (look.size * 0.72).rounded()), weight: .medium)
        dressHint()
    }

    /// A script begins with where it is, so the first line says that.
    private func dressHint() {
        let first = session.project.sections[section]?.blocks.first?.kind
        let words = first != .sceneHeading || !look.form.isScript ? "Start writing" : look.form.shown(.sceneHeading) == .inCapitals ? "INT. KITCHEN - NIGHT" : "Where it is set"
        hint.font = PageLook.font(look.size, weight: words == "Start writing" ? .regular : .semibold)
        hint.stringValue = words
        hint.sizeToFit()
    }

    /// Comes only with the page, never while someone types: whoever takes their first letter back sees no choice again.
    private func updateKinds() {
        if storage.length > 1 || page.hasMarkedText() { hasBegun = true }
        let isDue = !hasBegun && session.isEditable && isWritten() && session.project.hasNoWords
        if isDue {
            kinds.show(session.project.form) { [weak self] form in
                guard let self else { return }
                do { try session.setForm(form, at: selection) } catch { NSSound.beep() }
            }
            placeKinds()
        }
        if isDue { kinds.isHidden = false }
        guard kinds.isOffered != isDue else { return }
        kinds.isOffered = isDue
        if isDue || kinds.isHidden { return }
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            if let self, !kinds.isOffered { kinds.isHidden = true }
        }
    }

    /// What there is on the page beside the words, for whoever asks VoiceOver for help: the name in grey behind the caret, which is
    /// said once when it comes, and the line below an empty page.
    private func updateHelp() {
        page.setAccessibilityHelp(offered?.spoken ?? (kinds.isOffered ? "Below the text: \(kinds.buttons.map(\.words).joined(separator: ", "))" : nil))
    }

    private func placeKinds() {
        guard let width = page.textContainer?.size.width else { return }
        kinds.fit(width)
        kinds.setFrameOrigin(NSPoint(x: page.sideMargin - QuietButton.edge, y: page.topMargin + (look.size * 2.6).rounded()))
    }

    private func fill() {
        guard let section = shownSection else { return }
        isShowing = true
        // The same words are set anew, so the line that is held is still where it was among them.
        let position = held?.position, looked = foundMarks.looked, was = looked == nil ? nil : storage.string
        defer { held?.position = position }
        pictures?.keep(section.assets)
        shown.fill(storage, with: section, language, look, notesBefore: notesBefore, changes: shownMarks)
        isShowing = false
        if let was, was == storage.string { foundMarks.looked = looked }
        showMarks()
        placeFound()
        pending = nil
        touched = nil
        isComposing = false
        nextMarks = nil
        updateTitle()
        layOutPage()
        updateHint(isAnimated: false)
    }

    private func updateTitle() {
        let title = session.project.sections[section]?.title.string ?? "", name = nameOfSection(section)
        if titleField.stringValue != title {
            titleField.stringValue = title
            // Otherwise all of it can be selected, for example after Redo, and the next letter would replace it.
            titleField.currentEditor()?.selectedRange = NSRange(location: title.utf16.count, length: 0)
        }
        titleField.language = language.name.string
        titleField.setName(name)
        // With a title of its own, the chapter's number moves to the small line above. Its place is always there, so
        // nothing moves when the title says the number itself and the line stays empty.
        let beside = SectionNames.beside(name, section, in: session.project)
        // The line is what the printed book says there. VoiceOver goes on saying what the sidebar calls the chapter.
        let role = session.project.sections[section]?.header.role
        nameLabel.stringValue = title.isEmpty ? "" : role?.lineAboveTitle(
            title, number: session.project.sectionNumbers[section], language: session.project.language(of: section)
        ) ?? ""
        func spoken(_ words: String) -> String { side.isEmpty ? words : "\(words), \(side)" }
        titleField.setAccessibilityLabel(spoken(SectionNames.titleField(name, isSaid: !title.isEmpty && beside == nil)))
        let fullName = title.isEmpty ? name : [beside, title].compactMap(\.self).joined(separator: ", ")
        page.setAccessibilityLabel(spoken("Text of \(fullName)"))
        let heading = SectionNames.full(name, section, in: session.project)
        if heading != self.heading {
            self.heading = heading
            onHeading()
        }
    }

    /// What the section on the page is called, in one line.
    public private(set) var heading = ""
    /// Whether the author can see the title, and with it which section this is.
    public private(set) var isTitleInView = true
    /// One of these two is different now.
    public var onHeading: () -> Void = {}

    private func followTitle() {
        let isInView = visibleTop < titleField.frame.maxY - 4
        guard isInView != isTitleInView else { return }
        isTitleInView = isInView
        onHeading()
    }

    private func updateHint(isAnimated: Bool) {
        let isEmpty = storage.length <= 1 && session.isEditable
        if isEmpty { dressHint() }
        updateKinds()
        // The words themselves are only for the eye. This is how a field says them.
        page.setAccessibilityPlaceholderValue(isEmpty ? hint.stringValue : nil)
        updateHelp()
        guard isEmpty == hint.isHidden || hint.alphaValue != (isEmpty ? 1 : 0) else { return }
        if isEmpty || !isAnimated || Motion.isReduced {
            hint.alphaValue = isEmpty ? 1 : 0
            hint.isHidden = !isEmpty
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            hint.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated { self?.updateHint(isAnimated: false) }
        }
    }

    // MARK: Layout

    /// Puts the column in the middle, and the title above it.
    private func layOutPage() {
        guard let container = page.textContainer else { return }
        let width = page.frame.width
        let margin = PageLook.margin(for: width)
        let column = max(120, min(look.columnWidth, width - margin * 2)).rounded(.down)
        var side = ((width - column) / 2).rounded(.down)
        // The words stay where they are in the window, as far as there is room.
        if let heldColumn { side = max(margin, min(heldColumn - page.convert(NSPoint.zero, to: nil).x, width - margin - column)).rounded(.down) }
        // Text in a field starts two points in. The title has to stand exactly above the text.
        let nudge: CGFloat = 2
        var y: CGFloat = 36 - headroom
        let nameHeight = ceil(nameLabel.font?.boundingRectForFont.height ?? 16)
        nameLabel.frame = NSRect(x: side - nudge, y: y, width: column + nudge * 2, height: nameHeight)
        y += nameHeight + 2
        titleField.fit(column + nudge * 2)
        let titleHeight = titleField.height(for: column + nudge * 2)
        titleField.frame = NSRect(x: side - nudge, y: y, width: column + nudge * 2, height: titleHeight)
        y += titleHeight + (look.size * 1.4).rounded()
        hint.setFrameOrigin(NSPoint(x: side - nudge, y: y))
        defer { if !kinds.isHidden { placeKinds() } }

        let bottom = roomBelow
        page.sideMargin = side
        page.topMargin = y
        page.textContainerInset = NSSize(width: 0, height: ((y + bottom) / 2).rounded(.up))
        // A short chapter fills what is not covered, and no more, or it could be scrolled under the toolbar.
        page.minSize = NSSize(width: 0, height: max(trial?.height ?? 0, scroll.contentSize.height - scroll.contentView.contentInsets.top))
        if container.size.width != column {
            container.size = NSSize(width: column, height: .greatestFiniteMagnitude)
        }
        page.sizeToFit()
        page.needsDisplay = true
        followTitle()
    }

    /// Room below the last line, so it never has to be written at the very bottom of the window. In a low one, or below a
    /// tall bar, there is less of it: scrolled all the way down, the last lines are still there.
    private var roomBelow: CGFloat {
        let height = scroll.contentSize.height, free = height - scroll.contentView.contentInsets.top
        return min(max(120, (height * 0.45).rounded()), max(0, (free - look.size * 5).rounded(.down)))
    }

    /// Where the column is in the window while something beside the page comes and goes.
    private var heldColumn: CGFloat?

    /// Something comes beside the page for a while. The column stays where it is in the window as far as there is room, and not
    /// in the middle of what is left.
    public var holdsColumn: Bool {
        get { heldColumn != nil }
        set {
            guard isViewLoaded, newValue != holdsColumn else { return }
            heldColumn = newValue ? page.convert(NSPoint(x: page.sideMargin, y: 0), to: nil).x : nil
            keepingLine { layOutPage() }
        }
    }

    func widthDidChange() {
        let room = [page.frame.width, scroll.contentSize.height, scroll.contentView.contentInsets.top]
        guard isViewLoaded, !isLayingOut, room != laidOutFor else { return }
        laidOutFor = room
        keepingLine { layOutPage() }
    }

    public override func viewDidLayout() {
        super.viewDidLayout()
        coverDidChange()
        widthDidChange()
        followTitle()
    }

    /// What something above the page takes of the empty room over its title. So with the page at its top the title stays
    /// where it is, and further down the words do.
    public var headroom: CGFloat = 0 {
        didSet {
            guard headroom != oldValue else { return }
            loadViewIfNeeded()
            let hadCaret = isWritten() && caretLine() != nil
            view.additionalSafeAreaInsets.top = headroom
            view.needsLayout = true
            view.layoutSubtreeIfNeeded()
            keepingLine { layOutPage() }
            // It may have been in the first line, which is covered now.
            if hadCaret, caretLine().map({ $0.distance < 0 }) ?? true { page.scrollRangeToVisible(page.selectedRange()) }
        }
    }

    /// How much of the page the toolbar and a bar below it cover.
    private var covered: CGFloat?

    /// A bar over the page came or went. AppKit moves the words along with it. The author may be typing, so they stay
    /// where they are, except at the very top, which would otherwise be covered or leave a gap.
    private func coverDidChange() {
        placeLines()
        let clip = scroll.contentView, new = clip.contentInsets.top
        defer { covered = new }
        guard let covered, covered != new, clip.bounds.minY > 0.5 - new else { return }
        let target = NSRect(origin: NSPoint(x: 0, y: clip.bounds.minY + new - covered), size: clip.bounds.size)
        clip.scroll(to: clip.constrainBoundsRect(target).origin)
        scroll.reflectScrolledClipView(clip)
        // The line that is held is still where it was, only the edge it is measured from is another. If it is anywhere else,
        // somebody scrolled in the meantime.
        guard var hold = held, let position = hold.position, position < storage.length else { return held = nil }
        hold.distance -= new - covered
        hold.origin = clip.bounds.minY
        held = abs(distance(of: position) - hold.distance) < 1 ? hold : nil
    }

    /// How far below the top edge the line of a character starts.
    private func distance(of position: Int) -> CGFloat {
        layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: position), effectiveRange: nil).minY + page.topMargin - visibleTop
    }

    /// What stays where it is on the screen while the page is laid out anew.
    private struct Hold {
        /// A character, or nil for the very top of the page. That is the title, which may need more lines now.
        var position: Int?
        /// How far its line begins below the top edge.
        var distance: CGFloat = 0
        /// The author could see the caret.
        var hasCaret = false
        /// Where the page was scrolled to then. Anywhere else, somebody scrolled.
        var origin: CGFloat = 0
    }

    /// Changes the layout while the words the author is at stay where they are: the line of the caret on the page they write
    /// in, and else the line at the top.
    ///
    /// It is the same line for as long as nobody goes anywhere. Chosen anew at each step of a window getting narrower, it
    /// would creep up a little each time, and the page would not be back where it was when the room is.
    private func keepingLine(_ change: () -> Void) {
        placeLines()
        let clip = scroll.contentView
        holdLine()
        let wasLayingOut = isLayingOut
        isLayingOut = true
        change()
        if let position = held?.position {
            scrollTo(position, distance: held?.distance ?? 0)
        } else {
            scrollToTop()
            if held?.hasCaret == true, caretLine() == nil { page.scrollRangeToVisible(page.selectedRange()) }
        }
        held?.origin = clip.bounds.minY
        isLayingOut = wasLayingOut
        page.textDidMove()
    }

    /// Chooses the line anew only if somebody went elsewhere since.
    private func holdLine() {
        let y = scroll.contentView.bounds.minY
        guard held.map({ abs($0.origin - y) > 0.5 && !($0.position == nil && visibleTop <= 0.5) }) ?? true else { return }
        held = whatToHold()
        held?.origin = y
    }

    private func whatToHold() -> Hold {
        let caret = isWritten() ? caretLine() : nil
        if visibleTop <= 0 { return Hold(hasCaret: caret != nil) }
        guard let line = caret ?? topLine() else { return Hold() }
        return Hold(position: line.position, distance: line.distance)
    }

    /// The caret and how far below the top edge its line starts, if it is in view.
    private func caretLine() -> (position: Int, distance: CGFloat)? {
        placeLines()
        let caret = page.selectedRange().location
        guard storage.length > 0, caret < storage.length else { return nil }
        let line = layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: caret), effectiveRange: nil)
        let distance = line.minY + page.topMargin - visibleTop, clip = scroll.contentView
        guard distance > -line.height, distance < clip.bounds.height - clip.contentInsets.top else { return nil }
        return (caret, distance)
    }

    /// The first line in view and how far below the top edge it starts.
    private func topLine() -> (position: Int, distance: CGFloat)? {
        // It is the one that is held, so nothing has to be placed to know it.
        if placing != nil, let held, let position = held.position, held.origin == scroll.contentView.bounds.minY { return (position, held.distance) }
        placeLines()
        guard let container = page.textContainer, storage.length > 0 else { return nil }
        let edge = visibleTop
        let point = NSPoint(x: 0, y: max(0, edge - page.topMargin))
        let glyph = layout.glyphIndex(for: point, in: container)
        var line = NSRange()
        let rect = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &line)
        return (layout.characterIndexForGlyph(at: line.location), rect.minY + page.topMargin - edge)
    }

    /// The first point of the page not covered by the toolbar.
    private var visibleTop: CGFloat { scroll.contentView.bounds.minY + scroll.contentView.contentInsets.top }

    private func scrollTo(_ position: Int, distance: CGFloat) {
        let position = min(max(position, 0), max(0, storage.length - 1))
        // Everything above has to be laid out before a line knows where it is.
        layout.ensureLayout(forCharacterRange: NSRange(location: 0, length: position + 1))
        let rect = layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: position), effectiveRange: nil)
        let clip = scroll.contentView
        let target = NSPoint(x: 0, y: rect.minY + page.topMargin - distance - clip.contentInsets.top)
        // What comes after matters only near the end, where the page has to be long enough to be scrolled there.
        if target.y + clip.bounds.height > page.frame.height {
            layout.ensureLayout(forCharacterRange: NSRange(location: 0, length: storage.length))
            page.sizeToFit()
        }
        clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: target, size: clip.bounds.size)).origin)
        scroll.reflectScrolledClipView(clip)
    }

    // MARK: What the window asks for

    /// Shows a section where the author last was in it, or at its beginning.
    public func show(_ id: SectionID) {
        if id == section, storage.length > 0 { return home?.section == id.description ? comeBack() : stay() }
        show(id, at: visited[id])
    }

    /// Shows a section at a remembered place, with the same line at the top.
    public func show(_ id: SectionID, at place: WritingPlace?) {
        turn(to: id, at: place)
        if session.project.sections[id] != nil { endLook() }
    }

    func turn(to id: SectionID, at place: WritingPlace?) {
        guard let new = session.project.sections[id] else { return }
        loadViewIfNeeded()
        finishTyping()
        held = nil
        missed = nil
        if id != section || storage.length != new.length {
            // What the author only looked at is no place they were.
            let left = self.place
            if session.project.sections[section] != nil, left.section == section.description { visited[section] = left }
            session.endRun()
            note?.close()
            section = id
            hasBegun = false
            fill()
        }
        // The chapter can have changed since the place was remembered. Without its paragraph, nothing is selected.
        let known = place.flatMap { new.position(of: $0.caret) }, caret = known ?? 0
        select(caret..<min(caret + (known == nil ? 0 : place?.selected ?? 0), max(caret, new.length - 1)))
        if let place, let top = place.top, let position = new.position(of: top) {
            scrollTo(position, distance: place.topDistance)
        } else if place != nil {
            page.scrollRangeToVisible(page.selectedRange())
        } else {
            scrollToTop()
        }
        onMove()
    }

    func lastVisit(to id: SectionID) -> WritingPlace? { visited[id] }

    /// Where the author last was in a section on this page, or nil if it was never here.
    public func lastPlace(in id: SectionID) -> WritingPlace? {
        if let home { return home.section == id.description ? home : visited[id] }
        return id == section && isViewLoaded ? place : visited[id]
    }

    /// Shows a place the session named, moving the page only if it is out of view.
    public func go(to place: Place) {
        show(place.section)
        select(place.range)
        page.scrollRangeToVisible(page.selectedRange())
        onMove()
    }

    private func scrollToTop() {
        let clip = scroll.contentView
        clip.scroll(to: NSPoint(x: 0, y: -clip.contentInsets.top))
        scroll.reflectScrolledClipView(clip)
    }

    /// Brings a scene of the shown section into view, with the caret at its first word.
    public func reveal(_ scene: SceneID) {
        guard let current = session.project.sections[section],
              let block = current.scenes.first(where: { $0.id == scene })?.blocks.first,
              let position = current.position(of: block.id)
        else { return }
        finishTyping()
        endLook()
        select(position..<position)
        if position == 0 { return scrollToTop() }
        layout.ensureLayout(forCharacterRange: NSRange(location: 0, length: storage.length))
        let line = layout.lineFragmentUsedRect(forGlyphAt: layout.glyphIndexForCharacter(at: position), effectiveRange: nil)
        let clip = scroll.contentView
        let y = line.minY + page.topMargin - look.sceneGap - clip.contentInsets.top
        let target = clip.constrainBoundsRect(NSRect(origin: NSPoint(x: 0, y: y), size: clip.bounds.size)).origin
        if Motion.isReduced || view.window == nil {
            clip.scroll(to: target)
        } else {
            NSAnimationContext.runAnimationGroup { context in
                Motion.settle(context)
                clip.animator().setBoundsOrigin(target)
            }
        }
        scroll.reflectScrolledClipView(clip)
        onMove()
    }

    /// Where the author is now, to come back to. While they only look at something, that is where they last wrote.
    public var place: WritingPlace {
        if let home { return home }
        guard let current = session.project.sections[section] else {
            return WritingPlace(section: section, caret: .init(block: BlockID(UUID()), offset: 0))
        }
        return place(in: current)
    }

    private func place(in current: ProjectSection) -> WritingPlace {
        let selection = trial?.selection ?? page.selectedRange()
        let top = topLine()
        let isFound = selection.length > 0 && selection == foundSelection
        return WritingPlace(
            section: section, caret: current.spot(at: isFound ? selection.upperBound : selection.location), selected: isFound ? 0 : selection.length,
            top: top.map { current.spot(at: trial?.ownPosition(of: $0.position) ?? $0.position) }, topDistance: top.map { Double($0.distance) } ?? 0
        )
    }

    /// The same, held by the line the caret is in. For a change of the order, which can take the words around it
    /// somewhere else: what the author is looking at then stays where it was. Out of view, the top line has to do.
    public var placeByCaret: WritingPlace {
        var place = self.place
        guard home == nil, let line = caretLine() else { return place }
        place.top = place.caret
        place.topDistance = Double(line.distance)
        return place
    }

    /// The selected characters, as the session names them.
    public var selection: Place {
        if let home, let id = SectionID(home.section), let position = session.project.sections[id]?.position(of: home.caret) {
            return Place(section: id, range: position..<position)
        }
        let range = trial?.selection ?? page.selectedRange()
        return Place(section: section, range: range.location..<range.upperBound)
    }

    /// The scene the caret is in, or what the author looks at. Nil in a section's opening.
    public var scene: SceneID? {
        guard let current = session.project.sections[section] else { return nil }
        let block = current.location(at: foundMarks.looked?.lowerBound ?? trial?.selection.location ?? page.selectedRange().location).block
        return current.scenes.first { $0.blocks.contains { $0.id == block } }?.id
    }

    public func focus() {
        comeBack()
        view.window?.makeFirstResponder(page)
    }
    /// The text itself, not its title.
    public var placeToType: NSView { page }
    public func focusTitle() {
        view.window?.makeFirstResponder(titleField)
        // AppKit selects all of it, and the next letter would replace it.
        titleField.currentEditor()?.selectedRange = NSRange(location: titleField.stringValue.utf16.count, length: 0)
        page.scrollToVisible(titleField.frame)
    }

    public var textSize: CGFloat {
        get { look.size }
        set {
            guard newValue != look.size else { return }
            settle()
            let selection = page.selectedRange()
            keepingLine {
                look = PageLook(size: newValue, form: look.form.id)
                dress()
                fill()
                page.setSelectedRange(selection)
            }
        }
    }

    /// Begins a new scene at the caret. What follows the caret becomes the new scene's text. Selected words stay, and
    /// begin the new scene.
    public func addSceneBreak() {
        // At the start of a scene's text the new, empty scene is the one above.
        perform("New scene") { project, ids, id, range in try project.beginScene(at: range.lowerBound, in: id, ids: &ids) }
    }

    /// Whether something is selected that can wait as a scene of its own.
    public var canSetLoose: Bool { session.isEditable && session.project.canSetLoose(selection.range, in: section) }

    /// Takes the selected words out of the page. They wait as a scene under Not placed, and the caret stands where they were.
    /// - Returns: the sections that hold the new scenes, one for each scene the words came from.
    @discardableResult
    public func setLoose() -> [SectionID] {
        var holders: [SectionID] = []
        perform("Set as loose scene") { project, ids, id, range in
            let result = try project.setLoose(range, in: id, ids: &ids)
            holders = result.holders
            return result.caret
        }
        return holders
    }

    /// Whether these are the words that are selected here, on their way somewhere.
    public func isSource(of drag: any NSDraggingInfo) -> Bool { drag.draggingSource as? NSView === page }

    /// The same for words that are let go of outside the page.
    public func setDraggedLoose() -> [SectionID] {
        let holders = setLoose()
        // AppKit would delete what is selected once more, as for words that were moved to another app.
        page.isDragDone = true
        return holders
    }

    // MARK: The project changed

    private func projectDidChange(_ change: ProjectSession.Change) {
        guard isViewLoaded else { return }
        // From here on it is about the author's own words. A change somewhere else is no reason to take a version off the page.
        if let trial {
            if case .travel = change.cause { endTrying() } else if session.project.sections[section] != trial.words.own { endTrying() }
        }
        // Once the author writes on this page, it stays where they are.
        if isWritten() { missed = nil }
        if !isTaking { forgetOffer() }
        followForm()
        if let missed, session.project.sections[missed] != nil { return show(missed, at: visited[missed]) }
        guard session.project.sections[section] != nil else {
            if let home, SectionID(home.section).map({ session.project.sections[$0] != nil }) == true { return comeBack() }
            let earlier = missed ?? (isWritten() ? nil : section)
            if let old = change.previous.sections[section], storage.length == old.length { visited[section] = place(in: old) }
            // The section on the page is gone, for example because adding it was undone.
            var next = session.project.nearest(to: section, in: change.previous)
            if isWritten(), case .travel(let place?) = change.cause, session.project.sections[place.section] != nil { next = place.section }
            if let next { show(next, at: visited[next]) }
            missed = earlier
            return
        }
        if case .travel(let place) = change.cause, isWritten() {
            if let place, place.section != section, session.project.sections[place.section] != nil {
                show(place.section, at: visited[place.section])
            }
            update()
            if let place, place.section == section {
                endLook()
                select(place.range)
                page.scrollRangeToVisible(page.selectedRange())
            }
        } else {
            update()
        }
        onMove()
    }

    /// Makes the page show what the project has.
    private func update() {
        guard let current = shownSection else { return }
        if touched == nil, !page.hasMarkedText(), shown.shows(current, language, notesBefore: notesBefore, changes: shownMarks, in: storage) {
            isUpToDate = true
            // Its number can be another one now.
            let name = nameLabel.stringValue
            updateTitle()
            if nameLabel.stringValue != name { keepingLine { layOutPage() } }
            return
        }
        if isWritten() {
            placeLines()
            update(to: current)
        } else {
            updateBeside(to: current)
        }
    }

    /// Brings the page up to date that is only read. The line being read stays where it is.
    ///
    /// Placing a line takes time for every line above it. In a long chapter that is felt with each line that is typed far
    /// above the ones in view. The words themselves are exchanged at once, always, so whoever copies, looks for or reads
    /// them aloud has those of the project. But where nothing in view changes, nobody sees a line that is placed a moment
    /// later. So that waits until the hands rest, or until somebody looks (`placeLines`).
    private func updateBeside(to current: ProjectSection) {
        if placing == nil {
            holdLine()
            seen = paragraphsInView
        }
        isSeenChanged = false
        let drawn = seen.map(shown.drawn(in:)), title = titleField.stringValue, name = nameLabel.stringValue
        let wasLayingOut = isLayingOut
        isLayingOut = true
        isWaiting = true
        update(to: current)
        isWaiting = false
        isLayingOut = wasLayingOut
        placing?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.placeLines() }
        placing = work
        let canWait = held?.position != nil && seen != nil && !isSeenChanged && drawn == seen.map(shown.drawn(in:)) && foundMarks.isEmpty && shownMarks == nil
            && title == titleField.stringValue && name == nameLabel.stringValue
        guard canWait else { return placeLines() }
        // AppKit would go on with it by itself, and move the lines in view without the page being scrolled along.
        layout.backgroundLayoutEnabled = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    /// Set while the page is brought up to date without a look at where its lines are.
    private var isWaiting = false
    /// The title needs another room now.
    private var isLayoutDue = false
    /// Whether some lines are not where they belong yet.
    var areLinesWaiting: Bool { placing != nil || isWaiting }
    var isDrawnLater: Bool { isWaiting }

    private var paragraphsInView: Range<Int>? {
        guard let container = page.textContainer, storage.length > 0 else { return nil }
        let view = page.visibleRect.offsetBy(dx: -page.sideMargin, dy: -page.topMargin)
        let glyphs = layout.glyphRange(forBoundingRect: view, in: container)
        return Range((storage.string as NSString).paragraphRange(for: layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)))
    }

    func placeLines() {
        guard let work = placing, !isShowing, !isWaiting else { return }
        work.cancel()
        placing = nil
        seen = nil
        layout.backgroundLayoutEnabled = true
        // Somebody scrolled on. Then the line that was held is as much further up or down.
        let clip = scroll.contentView, moved = held.map { clip.bounds.minY - $0.origin } ?? 0
        held?.distance -= moved
        held?.origin = clip.bounds.minY
        keepingLine { if isLayoutDue { layOutPage() } }
        isLayoutDue = false
        if moved != 0 { held = nil }
        page.needsDisplay = true
    }

    private func update(to current: ProjectSection) {
        let composing = page.hasMarkedText() ? page.markedRange() : nil
        isShowing = true
        isUpToDate = true
        let marks = shown.drawn
        shown.update(storage, to: current, language, look, notesBefore: notesBefore, changes: shownMarks, touched: touched, composing: composing)
        touched = nil
        isShowing = false
        showMarks()
        if shown.drawn != marks, !isWaiting { page.needsDisplay = true }
        if shown.drawn.holes.count > marks.holes.count { page.forgetMarks(in: shown.drawn.holes.map { NSRange($0) }) }
        let oldTitle = titleField.stringValue, oldName = nameLabel.stringValue
        updateTitle()
        if titleField.stringValue != oldTitle || nameLabel.stringValue != oldName {
            // With the lines waiting, this comes with placing them.
            if isWaiting { isLayoutDue = true } else { layOutPage() }
        }
        updateHint(isAnimated: true)
    }

    /// Puts another text on the page for the same section. The page stays where it is scrolled to, because nothing above the
    /// words changes, and nobody is told: to everybody else the author is where they were.
    func exchange(for shown: ProjectSection, selecting range: Range<Int>, scrolledTo y: (CGFloat) -> CGFloat) {
        let clip = scroll.contentView, was = clip.bounds.minY, wasLayingOut = isLayingOut
        placeLines()
        isLayingOut = true
        update(to: shown)
        isShowing = true
        select(range)
        isShowing = false
        page.minSize.height = max(trial?.height ?? 0, scroll.contentSize.height - scroll.contentView.contentInsets.top)
        layout.ensureLayout(forCharacterRange: NSRange(location: 0, length: storage.length))
        page.sizeToFit()
        let target = NSRect(origin: NSPoint(x: 0, y: y(was)), size: clip.bounds.size)
        clip.scroll(to: clip.constrainBoundsRect(target).origin)
        scroll.reflectScrolledClipView(clip)
        held = nil
        isLayingOut = wasLayingOut
        placeFound()
        page.needsDisplay = true
        page.textDidMove()
    }

    func select(_ range: Range<Int>) {
        let range = NSRange(location: range.lowerBound, length: range.count)
        expected = range
        page.setSelectedRange(range)
        expected = page.selectedRange()
    }

    // MARK: Typing

    func viewWillEdit(_ range: NSRange?) {
        guard pending == nil else { return }
        selectionBefore = Range(page.selectedRange())
        asked = range.flatMap { Range($0) }
    }

    /// Where the caret was before a letter that the project refused.
    private var refused: Range<Int>?

    /// Nothing is being composed any more either. The input method would go on with letters that are not there.
    private func putCaretBack() {
        guard let refused else { return }
        self.refused = nil
        if page.hasMarkedText() {
            // AppKit sets the same letters once more for this, which is no edit.
            isShowing = true
            page.finishComposing()
            isShowing = false
            fill()
        }
        let end = max(0, storage.length - 1)
        select(min(refused.lowerBound, end)..<min(refused.upperBound, end))
    }

    private func viewReplaced(_ range: NSRange, delta: Int) {
        let old = range.location..<(range.upperBound - delta)
        if foundMarks.follow(old, delta) { page.needsDisplay = true }
        if isShowing {
            if let part = seen {
                // Right before the first paragraph in view is already in it.
                if old.upperBound < part.lowerBound || (old.upperBound == part.lowerBound && !old.isEmpty) {
                    seen = (part.lowerBound + delta)..<(part.upperBound + delta)
                } else if old.lowerBound < part.upperBound {
                    isSeenChanged = true
                }
            }
            if let position = held?.position {
                held?.position = position >= old.upperBound ? position + delta : min(position, max(old.lowerBound, old.upperBound + delta))
            }
            return
        }
        held = nil
        guard let earlier = pending else {
            pending = (old, range.upperBound, 1)
            return
        }
        // A second change before the first was handled. Both are read back from the view together.
        let end = max(earlier.newEnd, old.upperBound)
        pending = (
            min(earlier.old.lowerBound, old.lowerBound)..<(earlier.old.upperBound + end - earlier.newEnd),
            end + delta, earlier.count + 1
        )
    }

    func viewDidEdit() {
        let asked = asked
        self.asked = nil
        guard let edit = pending else {
            putCaretBack()
            // Composing can end without changing a letter. The looks left alone until now are put right.
            if isComposing, !page.hasMarkedText() {
                isComposing = false
                update()
            }
            return
        }
        pending = nil
        touched = edit.old
        // AppKit may move the caret only after this. It is still the same typing.
        expected = NSRange(location: edit.newEnd, length: 0)
        let wasComposing = isComposing
        isComposing = page.hasMarkedText()
        let before = selectionBefore ?? edit.old
        selectionBefore = nil
        isTaking = true
        defer { isTaking = false }
        do {
            isUpToDate = false
            if edit.count == 1 {
                try take(edit.old, asked, newEnd: edit.newEnd, wasComposing: wasComposing, before: before)
            } else {
                try readBack(before: before)
            }
            // The session tells of every change. If there was none, the view may still differ in its looks.
            if !isUpToDate { update() }
        } catch {
            // The project refused, so the page goes back to what the project has.
            fill()
            refused = before
            // AppKit is not done with the letter, and puts the caret behind it.
            DispatchQueue.main.async { [weak self] in self?.putCaretBack() }
        }
        if !isComposing { nextMarks = nil }
        isOffering = !isComposing
        // Otherwise AppKit is about to move the caret, and says so.
        if page.selectedRange() == expected { updateOffer() }
    }

    /// Hands one replaced range to the project.
    /// - Parameter asked: the part of it that AppKit meant to replace.
    private func take(_ replaced: Range<Int>, _ asked: Range<Int>?, newEnd: Int, wasComposing: Bool, before: Range<Int>) throws {
        var old = replaced
        var new = units(replaced.lowerBound..<newEnd)
        // The view may report more than it changed, for example the letters an accent could belong to. Between two equal
        // letters the words alone don't tell which one is new.
        if let asked, replaced.lowerBound <= asked.lowerBound, asked.upperBound <= replaced.upperBound {
            let was = shown.text(in: replaced), head = asked.lowerBound - replaced.lowerBound, tail = replaced.upperBound - asked.upperBound
            if head + tail <= new.count, was.prefix(head) == new.prefix(head), was.suffix(tail) == new.suffix(tail) {
                old = asked
                new = Array(new[head..<(new.count - tail)])
            }
        }
        // Letters that stayed the same keep their marks.
        if !old.isEmpty, !new.isEmpty {
            let was = shown.text(in: old)
            var head = zip(was, new).prefix { $0 == $1 }.count
            if head > 0, UTF16.isLeadSurrogate(was[head - 1]) { head -= 1 }
            var tail = zip(was[head...].reversed(), new[head...].reversed()).prefix { $0 == $1 }.count
            if tail > 0, UTF16.isTrailSurrogate(was[was.count - tail]) { tail -= 1 }
            old = (old.lowerBound + head)..<(old.upperBound - tail)
            new = Array(new[head..<(new.count - tail)])
        }
        let text = String(decoding: new, as: UTF16.self)
        let end = old.lowerBound + new.count
        let isTyping = !new.isEmpty
        let run: ProjectSession.Run? = text.contains("\n") ? nil : isTyping
            ? .init(
                .typing, in: section, from: old.lowerBound, to: end, continues: wasComposing,
                isWordEnd: text.first?.isWhitespace ?? false
            )
            : wasComposing
                ? .init(.typing, in: section, from: old.lowerBound, to: end, continues: true)
                : .init(
                    .deleting, in: section,
                    from: before.isEmpty && before.lowerBound == old.upperBound ? old.upperBound : old.lowerBound,
                    to: old.lowerBound
                )
        let id = section, marks = nextMarks
        try session.change(isTyping || wasComposing ? "Typing" : "Delete", run: run, at: Place(section: id, range: before), isWriting: true) {
            project, ids in
            try project.type(text, replacing: old, in: id, ids: &ids)
            if let marks, isTyping {
                try project.mark(old.lowerBound..<end, in: id) {
                    $0.styles = marks.styles
                    $0.language = marks.language
                }
            }
            return Place(section: id, range: newEnd..<newEnd)
        }
    }

    /// The fallback docs/FORMAT.md describes: the whole section, read from the page with its tags and marks.
    private func readBack(before: Range<Int>) throws {
        let id = section, storage = self.storage, caret = page.selectedRange()
        try session.change("Typing", at: Place(section: id, range: before), isWriting: true) { project, ids in
            guard let current = project.sections[id] else { return nil }
            try project.setSection(SectionText.read(storage, into: current, ids: &ids).section)
            return Place(section: id, range: caret.location..<caret.upperBound)
        }
    }

    private func units(_ range: Range<Int>) -> [unichar] {
        var units = [unichar](repeating: 0, count: range.count)
        (storage.string as NSString).getCharacters(&units, range: NSRange(location: range.lowerBound, length: range.count))
        return units
    }

    /// Something else is about to change the project. Nearly always nothing is being composed, and then nothing happens.
    private func finishForOthers() {
        if isTaking { return }
        let title = titleField.currentEditor() as? NSTextView
        if page.hasMarkedText() || pending != nil || title?.hasMarkedText() == true { finishTyping() }
    }

    /// Ends composing and hands over anything the view still holds, before something else changes the project.
    public func finishTyping() {
        endTrying()
        settle()
    }

    /// The same where nothing is done to the words, so whatever is tried stays.
    private func settle() {
        placeLines()
        page.finishComposing()
        (titleField.currentEditor() as? NSTextView)?.finishComposing()
        viewDidEdit()
    }

    /// Runs a command on the selection. The closure returns where the caret goes.
    /// - Returns: false if the project refused. Then nothing changed, on the page neither, and the caret is where it was.
    @discardableResult
    private func perform(
        _ name: String, isWriting: Bool = false, broughtIn: Bool = false, bringing pictures: [AssetName: Data] = [:],
        removed: Set<AssetName> = [], _ body: (inout Project, inout IdentityMaker, SectionID, Range<Int>) throws -> Int
    ) -> Bool {
        finishTyping()
        comeBack()
        guard session.isEditable else {
            NSSound.beep()
            return false
        }
        let place = selection
        do {
            let after = try session.change(name, at: place, isWriting: isWriting, broughtIn: broughtIn, bringing: pictures, removed: removed) { project, ids in
                let caret = try body(&project, &ids, place.section, place.range)
                return Place(section: place.section, range: caret..<caret)
            }
            nextMarks = nil
            if let after { select(after.range) }
            showNextLetter()
            isOffering = isWriting
            updateOffer()
            page.scrollRangeToVisible(page.selectedRange())
            return true
        } catch {
            NSSound.beep()
            return false
        }
    }

    /// Runs a command that leaves the words and the selection as they are.
    func changeLooks(_ name: String, _ body: (inout Project, inout IdentityMaker, SectionID, Range<Int>) throws -> Void) {
        finishTyping()
        comeBack()
        guard session.isEditable else { return NSSound.beep() }
        let place = selection
        do {
            try session.change(name, at: place) { project, ids in
                try body(&project, &ids, place.section, place.range)
                return place
            }
            select(place.range)
            showNextLetter()
        } catch {
            NSSound.beep()
        }
    }

    /// In an empty paragraph the caret takes the size of what will stand there.
    private func showNextLetter() {
        let caret = page.selectedRange()
        guard caret.length == 0, caret.location < storage.length,
              (storage.string as NSString).character(at: caret.location) == 0x0A,
              caret.location == 0 || (storage.string as NSString).character(at: caret.location - 1) == 0x0A
        else { return }
        let look = storage.attributes(at: caret.location, effectiveRange: nil)
        page.typingAttributes = look.filter { [.font, .foregroundColor, .paragraphStyle].contains($0.key) }
    }

    /// Return. A line that only says *** becomes a scene break, and a selected footnote opens.
    func insertParagraphBreak() {
        if page.selectedRange().length == 1, openNote(at: page.selectedRange().location) { return }
        if let line = sceneBreakLine {
            perform("New scene") { project, ids, id, _ in
                try project.type("", replacing: line.part, in: id, ids: &ids)
                if ProjectForm.named(project.form).isScript { return try project.beginScene(at: line.part.lowerBound, in: id, ids: &ids) }
                try project.splitScene(at: line.part.lowerBound, in: id, ids: &ids)
                return project.sections[id]?.position(of: line.block) ?? line.part.lowerBound
            }
            return
        }
        perform("Typing", isWriting: true) { project, ids, id, range in
            if !range.isEmpty { try project.type("", replacing: range, in: id, ids: &ids) }
            return try project.splitBlock(at: range.lowerBound, in: id, ids: &ids)
        }
    }

    /// The whole line the caret is at the end of, if it stands for a scene break.
    private var sceneBreakLine: (block: BlockID, part: Range<Int>)? {
        finishTyping()
        let place = selection
        guard place.range.isEmpty, place.range.lowerBound >= Self.sceneBreak.count,
              let current = session.project.sections[section],
              let block = current.blocks(touching: place.range).first?.block, block.plainText == Self.sceneBreak,
              let start = current.position(of: block.id), start + block.length == place.range.lowerBound
        else { return nil }
        return (block.id, start..<(start + block.length))
    }

    private static let sceneBreak = "***"

    func leaveUpwards() { focusTitle() }

    // MARK: Scripts

    /// The Tab key. In an empty line of a script, also inside a book, it leads to the other likely thing, and it takes what is offered.
    /// - Returns: false if it is an ordinary Tab here.
    func pressTab() -> Bool {
        if takeOffer() { return true }
        let place = selection
        guard session.isEditable, place.range.isEmpty, session.project.kindByTab(at: place.range.lowerBound, in: place.section) != nil else { return false }
        return perform("Typing", isWriting: true) { project, ids, id, range in
            _ = try project.turnLine(at: range.lowerBound, in: id, ids: &ids)
            return range.lowerBound
        }
    }

    /// The page shows the closing bracket of an aside already. Somebody who types it means that one.
    func isShownAlready(_ text: String) -> Bool {
        let range = page.selectedRange()
        return session.project.isClosingShown(text, at: range.location..<range.upperBound, in: section)
    }

    /// A letter was typed, and AppKit is done with it. "int." at the start of a line makes it a heading, in a step of its
    /// own, so that Undo leaves what was typed.
    func viewDidType(_ text: String) {
        let caret = page.selectedRange()
        // Most letters end no sign, and this is asked at every one.
        guard caret.length == 0, look.form.signs.contains(where: { $0.words.contains { $0.hasSuffix(text) } }), let sign = session.project.sign(before: caret.location, in: section),
              let element = look.form.element(sign.becomes) else { return }
        perform(element.title, isWriting: true) { project, ids, id, range in try project.follow(sign, before: range.lowerBound, in: id, ids: &ids) }
    }

    /// What could come next, in grey behind the caret. Only while the author types there: whoever clicks into a line or
    /// only reads it sees nothing.
    private(set) var offered: ShownOffer? { didSet { if offered != oldValue { offerChanged(oldValue) } } }
    private var isOffering = false
    private var offers = ScriptOffers()

    private func updateOffer() {
        let caret = page.selectedRange()
        guard isOffering, session.isEditable, caret.length == 0, !page.hasMarkedText(), pending == nil,
              let offer = offers.offer(at: caret.location, in: section, of: session.project)
        else { return offered = nil }
        offered = ShownOffer(offer: offer, position: caret.location)
    }

    func forgetOffer() {
        isOffering = false
        offered = nil
    }

    private func offerChanged(_ old: ShownOffer?) {
        for shown in [old, offered] { if let shown { page.setNeedsDisplay(page.strip(of: shown), avoidAdditionalLayout: false) } }
        updateHelp()
        guard let offered, offered.offer.words != old?.offer.words, NSWorkspace.shared.isVoiceOverEnabled, let window = page.window else { return }
        // It waits for what VoiceOver is saying about the letter that was typed.
        NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [
            .announcement: offered.spoken, .priority: NSAccessibilityPriorityLevel.low.rawValue,
        ])
    }

    @discardableResult
    func takeOffer() -> Bool {
        guard let offered, page.selectedRange() == NSRange(location: offered.position, length: 0) else { return false }
        return perform("Typing", isWriting: true) { project, ids, id, _ in try project.take(offered.offer, in: id, ids: &ids) }
    }

    /// The project is another kind of thing now, so the same words look otherwise.
    private func followForm() {
        guard session.project.form != look.form.id, session.project.sections[section] != nil else { return }
        let selection = page.selectedRange()
        look = PageLook(size: look.size, form: session.project.form)
        keepingLine {
            fill()
            page.setSelectedRange(selection)
        }
        showNextLetter()
    }

    // MARK: Styles

    func isOn(_ style: InlineStyle) -> Bool {
        let range = page.selectedRange()
        if range.length == 0 { return marks(at: range.location).styles.contains(style) }
        var isOn = true, hasText = false
        storage.enumerateAttribute(.textMarks, in: range) { value, run, stop in
            // Line breaks carry no marks.
            let text = (storage.string as NSString).substring(with: run)
            if text.allSatisfy(\.isNewline) { return }
            hasText = true
            if (value as? AttributeBox<Marks>)?.value.styles.contains(style) != true {
                isOn = false
                stop.pointee = true
            }
        }
        return isOn && hasText
    }

    /// The marks typing at a position would have: those of the letter before it, in the same paragraph.
    private func marks(at position: Int) -> Marks {
        if let nextMarks { return nextMarks }
        let text = storage.string as NSString
        let isAtStart = position == 0 || text.character(at: position - 1) == 0x0A
        let index = isAtStart ? position : position - 1
        guard index < storage.length else { return .none }
        var marks = (storage.attribute(.textMarks, at: index, effectiveRange: nil) as? AttributeBox<Marks>)?.value ?? .none
        // That says something about one bracket, and nothing about what is typed beside it.
        marks.styles = marks.styles.filter(\.isLook)
        return marks
    }

    /// The language marked for what is typed next, or nil for that of the paragraph.
    var languageOfNext: LanguageTag? { marks(at: page.selectedRange().location).language }

    func setNextLanguage(_ language: LanguageTag) {
        finishTyping()
        guard session.isEditable else { return NSSound.beep() }
        let caret = page.selectedRange().location
        var next = marks(at: caret)
        let block = session.project.sections[section]?.blocks(touching: caret..<caret).first?.block
        let isUsual = language == block?.header.language ?? self.language
        next.language = isUsual ? nil : language
        nextMarks = next
    }

    func toggle(_ style: InlineStyle) {
        finishTyping()
        comeBack()
        let selection = page.selectedRange()
        guard session.isEditable else { return NSSound.beep() }
        if selection.length == 0 {
            var next = marks(at: selection.location)
            next.styles.formSymmetricDifference([style])
            nextMarks = next
            return
        }
        let isOn = isOn(style), id = section
        let place = Place(section: id, range: selection.location..<selection.upperBound)
        _ = try? session.change(style == .strong ? "Bold" : "Italic", at: place) { project, _ in
            try project.mark(place.range, in: id) { marks in
                if isOn { marks.styles.remove(style) } else { marks.styles.insert(style) }
            }
            return place
        }
        select(place.range)
    }

    // MARK: Footnotes and pictures

    /// Footnotes are counted through the book, in the order it is read.
    private var notesBefore: Int {
        let project = session.project
        var count = 0
        for id in project.outline.all {
            if id == section { break }
            guard let section = project.sections[id] else { continue }
            if let known = noteCounts[id], known.section == section {
                count += known.count
            } else {
                noteCounts[id] = (section, section.noteCount)
                count += noteCounts[id]?.count ?? 0
            }
        }
        return count
    }

    private func note(at position: Int) -> (id: FootnoteID, number: Int)? {
        guard position < storage.length,
              let element = storage.attribute(.attachment, at: position, effectiveRange: nil) as? PageElement,
              case .note(let id, let number, _) = element.content
        else { return nil }
        return (id, number)
    }

    func pressNote(at position: Int) -> Bool {
        guard let (id, _) = note(at: position) else { return false }
        if let note, note.note == id, note.panel.isOpen {
            note.close()
            return true
        }
        if let closedNote, closedNote.id == id, closedNote.panel.wasClosedByThisClick { return true }
        return openNote(at: position)
    }

    @discardableResult
    func openNote(at position: Int) -> Bool {
        guard let (id, number) = note(at: position) else { return false }
        stay()
        // The other page can be clicked or, with VoiceOver, pressed while the author writes in this window's first.
        if !isWritten() { focus() }
        finishTyping()
        note?.close()
        // Behind the number and not on it, or the first letter after closing the note would replace it.
        select((position + 1)..<(position + 1))
        let editor = NoteEditor(id, in: section, session, clipboard, pictures)
        editor.onLeftBehind = { [weak self] in self?.onLeftBehind($0) }
        editor.onClose = { [weak self, weak editor] byKey in
            guard let self, let editor, self.note === editor else { return }
            self.note = nil
            closedNote = (id, editor.panel)
            // Back on the page, right behind the number. A click has already chosen another place.
            if byKey { self.focus() }
        }
        note = editor
        editor.open(number: number, at: page.frame(of: position), of: page)
        return true
    }

    /// A picture has the right size only once it was read. The line the author is at stays where it is.
    private func pictureArrived(_ name: AssetName) {
        var places: [NSRange] = []
        storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            if case .picture(let picture)? = (value as? PageElement)?.content, picture.asset == name { places.append(range) }
        }
        note?.pictureArrived()
        if places.isEmpty { return }
        keepingLine {
            for place in places { layout.invalidateLayout(forCharacterRange: place, actualCharacterRange: nil) }
            layOutPage()
        }
        if !Motion.isReduced {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.25
            page.layer?.add(fade, forKey: "picture")
        }
        page.needsDisplay = true
    }

    // MARK: Clipboard

    func write(_ type: NSPasteboard.PasteboardType, to board: NSPasteboard) -> Bool {
        finishTyping()
        let range = page.selectedRange()
        guard range.length > 0,
              let fragment = try? session.project.copy(range.location..<range.upperBound, in: section)
        else { return false }
        return clipboard.write(fragment, of: session.project.id, in: session.project.form, as: type, to: board, pictures: picture)
    }

    private func picture(_ name: AssetName) throws -> Data { try session.packageOfPictures.picture(name) }

    func cutSelection() {
        let board = NSPasteboard.general, clipboard = self.clipboard
        perform("Cut") { project, ids, id, range in
            let fragment = try project.cut(range, in: id, ids: &ids)
            board.clearContents()
            for type in clipboard.written where !clipboard.write(fragment, of: project.id, in: project.form, as: type, to: board, pictures: picture) {
                throw CocoaError(.fileWriteUnknown)
            }
            return range.lowerBound
        }
    }

    func paste(from board: NSPasteboard, _ type: NSPasteboard.PasteboardType) -> Bool {
        guard let text = clipboard.read(from: board)?.arriving(where: session.package.hasPicture) else { return false }
        return paste(text, broughtIn: !clipboard.comesFrom(session.project.id, board))
    }

    func pastePlain(from board: NSPasteboard) {
        guard let (text, leftBehind) = clipboard.plain(from: board) else { return NSSound.beep() }
        // Like typing, it takes on the style of what it lands in.
        let isDone = perform("Paste", broughtIn: !clipboard.comesFrom(session.project.id, board)) { project, ids, id, range in
            let length = project.sections[id]?.length ?? 0
            try project.type(text, replacing: range, in: id, ids: &ids)
            return range.upperBound + (project.sections[id]?.length ?? 0) - length
        }
        if isDone, let leftBehind { onLeftBehind(leftBehind) }
    }

    /// - Returns: false if the project refused. Then whoever dragged the words here still has them.
    private func paste(_ text: PastedText, broughtIn: Bool) -> Bool {
        let isDone = text.isEmpty || perform("Paste", broughtIn: broughtIn, bringing: text.pictures, removed: text.removed) { project, ids, id, range in
            let length = project.sections[id]?.length ?? 0
            try project.paste(text.fragment, replacing: range, in: id, ids: &ids)
            return range.upperBound + (project.sections[id]?.length ?? 0) - length
        }
        if isDone, let words = text.report.leftBehind { onLeftBehind(words) }
        return isDone
    }

    /// Dragging words is a paste and a deletion. The author sees one move, so it is one undo.
    func dragged(_ body: () -> Bool) -> Bool {
        finishTyping()
        stay()
        return session.drag(at: selection, body)
    }

    // MARK: For the window's own use

    var takesElements: Bool { true }
    var sceneStarts: [Int] { shown.drawn.sceneStarts }
    var letters: [Range<Int>] { shown.drawn.letters }
    var holes: [Range<Int>] { shown.drawn.holes }
    var ordinaryBrackets: [Range<Int>] { shownSection?.blocks.onPage(\.ordinaryBrackets) ?? [] }
    func setHole(_ isHole: Bool, at position: Int) {
        changeLooks(isHole ? "This is a hole" : "Not a hole") { project, _, id, _ in try project.setHole(isHole, at: position, in: id) }
    }
    /// The marks, while the section they belong to is on the page.
    var shownMarks: MarkedSection? { marks?.section.id == section ? marks : nil }
    /// The language of the text around everything that names none of its own.
    private var language: LanguageTag { session.project.language(of: section) }
    var quoteMarks: [ShownText.QuoteMark] { shown.drawn.quoteMarks }
    var sceneGap: CGFloat { look.sceneGap }
    /// What the page would look like if it were opened now. Tests compare it with what is there.
    var freshText: NSAttributedString? { shownSection.map { ShownText.render($0, language, look, notesBefore: notesBefore, changes: shownMarks) } }
    var scrollView: NSScrollView { scroll }
    var titleView: NSTextField { titleField }
    var nameView: NSTextField { nameLabel }
}

// MARK: - What AppKit tells

extension SectionEditor: NSTextViewDelegate, NSTextStorageDelegate, NSTextFieldDelegate {
    public nonisolated func textStorage(
        _ textStorage: NSTextStorage, didProcessEditing edited: NSTextStorageEditActions, range: NSRange,
        changeInLength delta: Int
    ) {
        MainActor.assumeIsolated {
            if edited.contains(.editedCharacters) { viewReplaced(range, delta: delta) }
            if isShowing, let seen, NSIntersectionRange(range, NSRange(seen)).length > 0 { isSeenChanged = true }
        }
    }

    public func textViewDidChangeSelection(_ notification: Notification) {
        guard notification.object as? NSTextView === page, pending == nil, !isShowing, !page.hasMarkedText() else { return }
        if !isLayingOut {
            placeLines()
            held = nil
        }
        if page.selectedRange() != expected {
            expected = nil
            nextMarks = nil
            session.endRun()
            isOffering = false
        }
        updateOffer()
        onMove()
    }

    public func controlTextDidChange(_ notification: Notification) {
        guard notification.object as? NSTextField === titleField else { return }
        let id = section
        // A title is one line, however it was pasted.
        let title = titleField.stringValue.split(whereSeparator: \.isNewline).joined(separator: " ")
        let wasComposing = isComposingTitle, editor = titleField.currentEditor() as? NSTextView
        isComposingTitle = editor?.hasMarkedText() == true
        isTaking = true
        defer { isTaking = false }
        do {
            try session.change("Title", run: .init(.titling, in: id, from: 0, to: 0, continues: wasComposing)) { project, _ in
                try project.updateSection(id) { $0.title = ExactString(title) }
                return nil
            }
        } catch {
            // It can't be kept, so it must not look as if it were.
            NSSound.beep()
            isComposingTitle = false
            let caret = editor?.selectedRange().upperBound, typed = titleField.stringValue.utf16.count
            editor?.finishComposing()
            updateTitle()
            if let caret { editor?.setSelectedRange(NSRange(location: max(0, caret - max(0, typed - titleField.stringValue.utf16.count)), length: 0)) }
        }
        layOutPage()
    }

    public func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard control === titleField else { return false }
        switch command {
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)),
             #selector(NSResponder.cancelOperation(_:)):
            focus()
            select(0..<0)
            return true
        case #selector(NSResponder.moveDown(_:)):
            // From the last line of the title, down leads into the text.
            guard textView.selectedRange().upperBound == (textView.string as NSString).length else { return false }
            focus()
            select(0..<0)
            return true
        default: return false
        }
    }
}
