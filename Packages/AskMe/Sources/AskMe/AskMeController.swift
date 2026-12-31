import AppKit
import PinboardPage
import ProjectEditor
import ProjectModel
import ProjectSession

/// One question from the author's own book, for an evening on which they feel they should write and have nothing to write.
/// What they jot down is a note on the pinboard, and never gets into the book.
///
/// It is only here because the author asked. It counts nothing, reminds of nothing, and says neither why it asks nor what
/// could be answered.
public final class AskMeController: NSViewController, InPlaceOfPage {
    /// The author is done and goes back to the page.
    public var onLeave: () -> Void = {}
    /// They want to see the words a question comes from.
    public var onGo: (Passage, SectionID) -> Void = { _, _ in }
    /// Something can't be done, in words for the author.
    public var onProblem: (String) -> Void = { _ in }

    private let desk: PinboardDesk, sources: [any QuestionSource]
    private var session: ProjectSession { desk.session }
    private var dice: any RandomNumberGenerator
    public private(set) var question: OwnQuestion?
    private var source: (any QuestionSource)?
    /// It is out of sight and not done: they went to look something up, or something else has the window for a while. The
    /// same question waits for them, with the note they began.
    private var left: (pin: PinID?, Void)?
    private var isLookingUp = false
    private var isShown = false

    let column = AskMeColumn()
    let note: NewNoteView

    public init(_ desk: PinboardDesk, _ sources: [any QuestionSource], dice: any RandomNumberGenerator = SystemRandomNumberGenerator()) {
        (self.desk, self.sources, self.dice) = (desk, sources, dice)
        note = NewNoteView(desk, hint: "Anything that comes to mind. It goes on the pinboard, not into the book.")
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    public override func loadView() {
        column.note = note
        column.frame = NSRect(x: 0, y: 0, width: 760, height: 640)
        note.onLeave = { [weak self] in self?.onLeave() }
        note.onProblem = { [weak self] in self?.onProblem($0) }
        column.place.onPress = { [weak self] in self?.look() }
        column.another.onPress = { [weak self] in self?.askAnother() }
        column.never.onPress = { [weak self] in self?.neverAgain() }
        column.done.onPress = { [weak self] in self?.onLeave() }
        view = column
    }

    public var textSize: CGFloat = PageLook.usualSize { didSet { column.scale = textSize / PageLook.usualSize } }

    // MARK: Coming and going

    public override func viewWillAppear() {
        super.viewWillAppear()
        appear()
    }

    public override func viewDidAppear() {
        super.viewDidAppear()
        focus()
    }

    public override func viewWillDisappear() {
        super.viewWillDisappear()
        disappear()
    }

    func appear() {
        guard !isShown else { return }
        isShown = true
        defer { left = nil }
        // Whoever comes back goes on with it, unless it isn't open any more.
        guard let left, let question else { return next(after: nil) }
        let all = sources.map { $0.questions() }, pin = left.pin.flatMap { session.words(of: .pin($0)) == nil ? nil : $0 }
        if let now = all.joined().first(where: { $0.id == question.id }) {
            show(now, among: all, goingOnIn: pin)
        } else if question.who != nil, pin != nil {
            // Nobody asks about them any more, because there is this note.
            show(question, among: all, goingOnIn: pin)
        } else { next(after: nil) }
    }

    func disappear() {
        guard isShown else { return }
        isShown = false
        if left == nil { left = (note.pin, ()) }
        note.end()
    }

    /// The author left it, and the next time they are asked something else. Only who went to look something up comes back to it.
    public func closed() {
        disappear()
        if !isLookingUp { left = nil }
        isLookingUp = false
    }

    /// The note, or with nothing to ask the page itself, so that Escape leaves it.
    public var placeForKeyboard: NSView? { question == nil ? column : note.placeToType }
    public func focus() { view.window?.makeFirstResponder(placeForKeyboard) }

    /// The book was read. If there was nothing to ask, there may be something now. A question never becomes another one under
    /// the author's eyes.
    public func readingChanged() {
        if let question, let source {
            let now = source.readAgain(question)
            return now == question ? () : goOn(now)
        }
        guard isShown else { return }
        next(after: nil)
        if question != nil { focus() }
    }

    /// The author gave somebody or somewhere another name everywhere, maybe while this is open. It stays the same question, with
    /// the note they began.
    public func renamed(_ id: ItemID, to name: String, _ changes: [Project.NameChange]) {
        guard let question, let source else { return }
        goOn(source.renamed(question, id, to: name, raisedBy: question.raisedBy.following(changes)))
    }

    private func goOn(_ now: OwnQuestion) {
        let isKnown = now.id == question?.id
        question = now
        guard isShown else { return }
        if !isKnown { session.memory.wasAsked(now.id) }
        put(now, among: sources.map { $0.questions() }, fades: false)
        note.goOn(for: now.about, spoken: Self.spoken(now))
    }

    // MARK: Asking

    private func next(after current: OwnQuestion?) {
        let all = sources.map { $0.questions() }, next = NextQuestion.choose(among: all, asked: session.memory.asked, current: current?.id, &dice)
        source = next.flatMap { next in all.firstIndex { $0.contains { $0.id == next.id } } }.map { sources[$0] }
        show(next, among: all)
        if let next { session.memory.wasAsked(next.id) }
    }

    private func show(_ new: OwnQuestion?, among all: [[OwnQuestion]], goingOnIn pin: PinID? = nil) {
        note.end()
        question = new
        guard let new else { return column.show(nil, place: "", mayAskAnother: false) }
        put(new, among: all)
        note.begin(for: new.about, spoken: Self.spoken(new), goingOnIn: pin)
    }

    private static func spoken(_ question: OwnQuestion) -> String { "Your note. \(question.words)" }

    private func put(_ question: OwnQuestion, among all: [[OwnQuestion]], fades: Bool = true) {
        let project = session.project
        column.show(
            (question.words, QuotedSentence(for: question, in: project), question.who), place: Contents(project).fullName(of: question.section, in: project),
            mayAskAnother: all.joined().contains { $0.id != question.id }, fades: fades
        )
    }

    /// Without a word about the one before. What was written about it stays.
    func askAnother() {
        guard let question else { return }
        next(after: question)
        focus()
        guard let window = view.window, let words = self.question?.words else { return }
        // The keyboard stays in the note, so nobody would hear that something else is asked.
        NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [.announcement: words, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    func neverAgain() {
        guard let question, question.who != nil, let source else { return NSSound.beep() }
        note.end()
        do { try source.neverAgain(question) } catch { return NSSound.beep() }
        next(after: question)
        focus()
    }

    private func look() {
        guard let question else { return }
        isLookingUp = true
        onGo(question.raisedBy, question.section)
    }

    /// With nothing to ask, the page itself has the keyboard, and nobody else would make a command of Escape.
    public override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onLeave() } else { super.keyDown(with: event) }
    }

    public override func cancelOperation(_ sender: Any?) { onLeave() }
}
