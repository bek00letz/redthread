import Foundation
import ProjectFile
import ProjectModel

/// One open project. Every edit goes through here, so undo, the journal and saving never miss one.
///
/// It knows nothing about windows. A document tells it when to save; the views change the project with
/// `change` and hear about every change, whoever made it.
@MainActor
public final class ProjectSession {
    public typealias Place = ProjectHistory.Place

    /// Something the author should know. The window decides how to say it.
    public enum Trouble: Hashable, Sendable {
        /// The latest writing is only in memory. Saving may still work.
        case journalStopped
    }

    /// Edits that belong together in one undo, such as the letters of a sentence.
    public struct Run: Hashable, Sendable {
        public enum Kind: Hashable, Sendable {
            case typing, deleting, titling
            /// The colour of a label, while the author tries one after the other.
            case coloring(LabelID)
            /// The words of a footnote.
            case noting(FootnoteID)
            /// What the author has in their head about a scene.
            case jotting(NoteOwner)
            /// The words of a note on the pinboard. Nil until the first letter has pinned it.
            case pinning(PinID?)
            /// The note about a person or a place.
            case describing(ItemID)
            /// Rows of the sidebar go up or down step by step.
            case moving([Moved])

            /// Letters, in the text, a title or a note.
            var isTyping: Bool {
                switch self {
                case .typing, .deleting, .titling, .noting, .jotting, .pinning, .describing: true
                case .coloring, .moving: false
                }
            }
        }

        /// A row by what it holds. The section around a scene changes on the way.
        public enum Moved: Hashable, Sendable {
            case section(SectionID)
            case scene(SceneID)
        }

        public var kind: Kind
        /// Where words change. Nil for a move, which is about no words.
        public var section: SectionID?
        /// Where this edit began, and where the next one has to begin to belong to the same run.
        public var start: Int
        public var end: Int
        /// The edit certainly continues the last one, as every step of composing a character does.
        public var continues: Bool
        /// The run may end just before this edit, because a word was finished.
        public var isWordEnd: Bool

        public init(
            _ kind: Kind, in section: SectionID?, from start: Int, to end: Int, continues: Bool = false,
            isWordEnd: Bool = false
        ) {
            self.kind = kind
            self.section = section
            self.start = start
            self.end = end
            self.continues = continues
            self.isWordEnd = isWordEnd
        }
    }

    /// Told after every change, undo and redo.
    public struct Change {
        public enum Cause: Hashable, Sendable {
            case edit
            /// Undo, redo or a reload. The place is what the author should be shown.
            case travel(Place?)
        }

        public let cause: Cause
        public let previous: Project
    }

    public private(set) var package: ProjectPackage
    public private(set) var history = ProjectHistory()
    public let recovery: OpenedProject.Recovery
    /// Writing from before that could not be brought back this time.
    public let waiting: [OpenedProject.Waiting]
    /// Only shows something, such as an older version. It has no file and no journal, and nothing can be written in it.
    public let isOnlyLooking: Bool
    /// A copy to try things on, with an undo of its own. Nothing of it is kept until it is adopted.
    public let isTrial: Bool
    /// What was given to look at, without marks.
    private var looked: Project?
    private let owner: ProjectSession?
    /// True until the author gives the project a name and place.
    public private(set) var isUnnamed: Bool
    public private(set) var trouble: Set<Trouble> = []
    public let folders: WorkFolders
    public let file: FileKeeper
    /// Which file of the project this is, for whoever has to know a copy from it.
    public let bookFile: BookFile

    /// What the window remembers. Changing it is cheap; it reaches the disk with the journal.
    public var memory: WindowMemory {
        didSet { if memory != oldValue { isMemoryUnsaved = true; schedule() } }
    }

    /// Set by the document, so that AppKit knows of every save. It writes exactly this copy to the project's file,
    /// tells the session through `saved`, and throws what `FileKeeper` threw. Without it the session writes itself.
    public var saveFile: ((ProjectPackage) async throws -> Void)?

    /// Which day it is where the author is. Tests bring their own.
    public var clock = WritingClock()

    /// Whether the author is writing right now. Every letter is told to it here, wherever it was typed.
    public let attention: WritingAttention

    /// The words that spelling leaves alone. It has no names until somebody has read the book for them.
    public let knownWords = KnownWords()

    private var ids: IdentityMaker
    private let journal: JournalKeeper
    private var finishers: [(owner: () -> AnyObject?, finish: () -> Void)] = []
    private var isFinishing = false
    private var observers: [(owner: () -> AnyObject?, tell: (Change) -> Void)] = []
    private var troubleHandler: (() -> Void)?
    /// How long closing waits for whoever asked to be told.
    var closingLimit = Duration.seconds(1)
    private var closers: [(owner: () -> AnyObject?, finish: () async -> Void)] = []
    /// The project as its file has it, or as it was when it was new and empty.
    private var savedProject: Project?
    /// What the journal holds. Nil if it could not be written yet.
    private var recordedProject: Project?
    private var recordedState: String?
    /// What the journal from before still has, whole, as long as there was no room to begin it again. Nil once there was.
    private var heldFromBefore: Project?
    /// Whether the project's own file is there, as far as was seen when it last mattered.
    private var fileState = FileState.there

    private enum FileState { case there, gone, unsure }
    let journalFolder: URL?
    private let unsettledJournals: [URL]
    private var recording: Task<Void, Never>?
    private var journalTurn = 0
    private var isMemoryUnsaved = false
    private var pending: Task<Void, Never>?
    private var isClosed = false
    /// The file the author goes back to, as it is being saved with a version of what is here, and then as it was saved.
    private var goingBack: (project: Project, saved: ProjectPackage?)?
    /// Nothing can be written while the app looks whether all of it is safe, so that nothing comes in behind its back.
    private var isHeld = false
    private var isKeeping = false
    /// The pictures that are leaving the file right now.
    private var watches: [PictureWatch] = []
    /// How often a change threw.
    private var refusals = 0
    private var run: (run: Run, length: Int, time: ContinuousClock.Instant)?
    private var group: (name: String, project: Project, place: Place?, brought: WrittenWords?)?

    /// The longest a change waits before it is written to the journal.
    public static let journalDelay = Duration.milliseconds(500)
    /// A pause this long ends a run of typing.
    static let runPause = Duration.seconds(4)
    /// After this many characters a run ends at the next space, so one undo never takes back a whole page.
    static let runLength = 120

    /// - Parameter recoveredName: what Undo calls going back to the last save after a crash.
    public init(
        _ opened: OpenedProject, recoveredName: String = "Recovered writing", ids: IdentityMaker = IdentityMaker(),
        attention: WritingAttention = WritingAttention()
    ) {
        self.attention = attention
        package = opened.package
        isOnlyLooking = false
        isTrial = false
        owner = nil
        recovery = opened.recovery
        waiting = opened.waiting
        isUnnamed = opened.isUnnamed
        memory = opened.memory
        folders = opened.folders
        bookFile = BookFile(opened.package.project.id, at: opened.package.location, isUnnamed: opened.isUnnamed, in: opened.folders)
        file = FileKeeper(opened.folders, journal: opened.journal.folder, book: bookFile)
        journal = JournalKeeper(opened.journal)
        journalFolder = opened.journal.folder
        unsettledJournals = opened.unsettled
        recordedProject = opened.isJournalBehind ? nil : opened.package.project
        heldFromBefore = opened.isJournalBehind ? opened.package.project : nil
        recordedState = opened.package.savedState
        self.ids = ids
        let address = opened.package.location?.standardizedFileURL.path
        memory.decide(for: &package, at: address)
        package.takeRemovals(Set(memory.removed.filter { $0.file == address }.flatMap(\.pictures).compactMap { AssetName($0) }))
        savedProject = opened.isNew || opened.package.savedState != nil ? opened.package.project : nil
        if case .broughtBack(let saved) = opened.recovery {
            savedProject = saved
            // Going back to the last save is an ordinary undo, so it can itself be undone.
            history.record(recoveredName, before: saved)
        }
        if opened.isJournalBehind { trouble = [.journalStopped] }
        knownWords.ignored = project.wordsSpelledRight
        rememberFile()
        Readings.isWanted(opened.package.project.id, in: opened.folders)
    }

    /// Something to look at on the page, drawn by the same code as writing. Nothing of it reaches the disk, and
    /// nothing of it is counted as written.
    /// - Parameter owner: the session of the open project. Older versions share their pictures with it.
    public convenience init(lookingAt project: Project, folders: WorkFolders, besides owner: ProjectSession? = nil) {
        self.init(outOfFile: project, folders: folders, besides: owner, isTrial: false)
    }

    /// A copy to rearrange before anything is decided: every command and undo work as always, and nothing of it
    /// reaches the disk or the open project. `adopt` takes over what came of it.
    public convenience init(trying project: Project, folders: WorkFolders, besides owner: ProjectSession? = nil) {
        self.init(outOfFile: project, folders: folders, besides: owner, isTrial: true)
    }

    private init(outOfFile project: Project, folders: WorkFolders, besides owner: ProjectSession?, isTrial: Bool) {
        self.owner = owner
        attention = WritingAttention()
        looked = project
        package = ProjectPackage(project: project)
        isOnlyLooking = !isTrial
        self.isTrial = isTrial
        recovery = .nothing
        waiting = []
        isUnnamed = true
        memory = WindowMemory()
        self.folders = folders
        bookFile = BookFile(project.id, at: nil, isUnnamed: true, in: folders)
        file = FileKeeper(folders)
        journal = JournalKeeper(nil)
        journalFolder = nil
        unsettledJournals = []
        recordedProject = project
        ids = IdentityMaker()
        savedProject = project
        isClosed = true
        knownWords.ignored = project.wordsSpelledRight
    }

    /// Shows something else in the same place. Only for a session that looks.
    public func look(at project: Project) {
        looked = project
        show(project)
    }

    /// Whether this is what it looks at, with or without the changes in it.
    public func isLooking(at project: Project) -> Bool { looked == project }

    /// Shows a section with both texts in it in place of its own, or its own again.
    public func look(atBoth marked: MarkedSection?) {
        guard var project = looked else { return }
        if let marked { try? project.setSection(marked.section) }
        show(project)
    }

    private func show(_ project: Project) {
        guard isOnlyLooking, project != self.project else { return }
        let previous = self.project
        package.project = project
        tell(.edit, previous: previous)
    }

    /// Where the files of the pictures are, as they are now.
    public var packageOfPictures: ProjectPackage { owner?.package ?? package }

    public var project: Project { package.project }
    public var isEditable: Bool { !isOnlyLooking && package.access == .editable }

    /// Whether the file is behind what is here. A new project nobody wrote in has nothing to lose.
    public var hasUnsavedChanges: Bool { savedProject != project }

    /// Whether the file has everything that is here. Parts can be missing in it that the author did not change: they
    /// stand in for some that are still on their way (`ProjectPackage.keepOpenParts`). The journal has those, so they are
    /// no reason to save, which could get in the way of what is coming.
    ///
    /// Something can also have deleted the file since, or put another in its place. Then nothing is in it (`lookForFile`).
    private var isAllInFile: Bool { !hasUnsavedChanges && !package.holdsPartsNotInFile && fileState == .there }

    /// Looks whether the file is still there and still this project, before anything depends on it that can't be undone. A
    /// drive that doesn't answer doesn't hold up closing. The journal then stays, as if the file was gone.
    func lookForFile() async {
        guard !isUnnamed, isEditable, let url = package.location else { return }
        let id = project.id
        let isThere = await Background.run(for: .seconds(2)) { JournalClaims.isThere(id, at: url.path) } ?? nil
        fileState = isThere.map { $0 ? .there : .gone } ?? .unsure
    }

    /// Whether to save before this is closed. If the journal can't be written, only the file is left for everything.
    public var needsSaving: Bool { hasUnsavedChanges || !isAllInFile && trouble.contains(.journalStopped) }

    /// Where whoever tells a section or a scene by "I" tells next, for when it is deleted and the author said who that is. Only
    /// whoever reads the book knows.
    public var nextTold: (_ place: Subject, _ after: Project) -> SectionID? = { _, _ in nil }

    // MARK: Hearing about changes

    /// Calls back after every change for as long as the owner lives.
    public func observe(_ owner: AnyObject, _ tell: @escaping (Change) -> Void) {
        observers.append(({ [weak owner] in owner }, tell))
    }

    /// Calls right before anything changes the project: an edit, Undo and Redo, or another state of the file. A view in which
    /// a letter is being composed ends that here, so the input method never goes on with words that are no longer there.
    /// This is the one place for it, so no command has to remember. The view that makes the change itself does nothing.
    public func beforeChanges(_ owner: AnyObject, _ finish: @escaping () -> Void) {
        finishers.append(({ [weak owner] in owner }, finish))
    }

    func finishComposing() {
        // What is handed over now is a change as well.
        if isFinishing { return }
        isFinishing = true
        defer { isFinishing = false }
        finishers.removeAll { $0.owner() == nil }
        for finisher in finishers { finisher.finish() }
    }

    /// For those who keep files of their own about the project. The author's words are safe before anyone is called, so
    /// closing gives them `closingLimit` and goes on without them.
    public func beforeClosing(_ owner: AnyObject, _ finish: @escaping () async -> Void) {
        closers.append(({ [weak owner] in owner }, finish))
    }

    public func onTrouble(_ tell: @escaping () -> Void) { troubleHandler = tell }

    private func tell(_ cause: Change.Cause, previous: Project) {
        for watch in watches { watch.look(at: project) }
        if project.decisions != previous.decisions { knownWords.ignored = project.wordsSpelledRight }
        observers.removeAll { $0.owner() == nil }
        let change = Change(cause: cause, previous: previous)
        for observer in observers { observer.tell(change) }
    }

    // MARK: Editing

    /// The one way to change the project. If the change throws, nothing happened.
    /// - Parameters:
    ///   - name: what Undo calls it, such as "Typing".
    ///   - run: set for edits that join the one before.
    ///   - place: the selection before the change. The closure returns the one after it.
    ///   - isWriting: words were typed, dictated or deleted in the text, so they count for the day. Nothing else does
    ///     (docs/FORMAT.md, "Writing history"), so whoever says nothing is not counted.
    ///   - broughtIn: the words come from outside the book, by pasting or dropping. They are in the history as that, and
    ///     never as written. Words that were in the book already are neither.
    ///   - pictures: the files of the pictures the change brings along. The project keeps each once, however often it is
    ///     brought, and undoing the change leaves the file for Redo and for older versions.
    ///   - removed: pictures whose places the change brings from a book that removed them. This one then knows it too, for as
    ///     long as it shows such a place.
    @discardableResult
    public func change(
        _ name: String, run: Run? = nil, at place: Place? = nil, isWriting: Bool = false, broughtIn: Bool = false,
        bringing pictures: [AssetName: Data] = [:], removed: Set<AssetName> = [],
        _ body: (inout Project, inout IdentityMaker) throws -> Place?
    ) throws -> Place? {
        try change(name, run: run, at: place, isWriting: isWriting, broughtIn: broughtIn, bringing: pictures, removed: removed, jotting: nil, body)
    }

    /// - Parameter owner: whose note in the author's head changes. It isn't writing, and still work on that scene.
    @discardableResult
    func change(
        _ name: String, run: Run?, at place: Place?, isWriting: Bool, broughtIn: Bool = false, bringing pictures: [AssetName: Data] = [:],
        removed: Set<AssetName> = [], jotting owner: NoteOwner?,
        _ body: (inout Project, inout IdentityMaker) throws -> Place?
    ) throws -> Place? {
        var isRefused = true
        defer { if isRefused { refusals += 1 } }
        guard isEditable, !isHeld else { throw PackageError.readOnly }
        finishComposing()
        let previous = project
        var changed = previous
        let after = try body(&changed, &ids)
        guard changed != previous else {
            isRefused = false
            return after
        }
        changed = package.namingGone(in: changed, since: previous)
        changed.keepTellers(since: previous, ids: &ids, heir: nextTold)
        if !pictures.isEmpty {
            // All of them, or none.
            var package = package
            for (name, data) in pictures { _ = try package.addPicture(data, fileExtension: name.fileExtension) }
            self.package = package
        }
        package.noteRemovedElsewhere(removed)
        package.project = changed
        isRefused = false
        let brought = broughtIn ? WrittenWords(from: previous, to: changed, on: clock.today, broughtIn: true) : nil
        if let earlier = group {
            // Counted with the whole of it, at the end.
            if let brought { group?.brought = earlier.brought?.and(brought) ?? brought }
        } else {
            if let run, joins(run) {
                history.extendLatest(after: after)
                // A row that is back where it began. An undo that does nothing would only puzzle.
                if case .moving = run.kind, history.past.last?.changesNothing(in: changed) == true {
                    history.forgetLatest()
                    self.run = nil
                    schedule()
                    tell(.edit, previous: previous)
                    return after
                }
            } else {
                history.record(name, before: previous, at: place, after: after)
                self.run = nil
            }
            if isWriting { history.countLatest(in: &package.writing, now: changed, on: clock.today) }
            if let brought { history.countLatest(brought, in: &package.writing) }
        }
        if isWriting || owner != nil { rememberWork(at: after, jotting: owner) }
        if let run {
            let length = (self.run?.length ?? 0) + abs(run.end - run.start)
            self.run = (run, length, .now)
        } else {
            self.run = nil
        }
        schedule()
        if isWriting || run?.kind.isTyping == true { attention.wrote() }
        tell(.edit, previous: previous)
        return after
    }

    /// The letter just written pinned a new note. The next one goes on in it.
    func goOn(in pin: PinID) { if case .pinning(nil) = run?.run.kind { run?.run.kind = .pinning(pin) } }

    /// The same after `together`, which ends what was being written.
    func goOn(in pin: PinID, after first: Run) {
        guard group == nil else { return }
        var first = first
        first.kind = .pinning(pin)
        run = (first, abs(first.end - first.start), .now)
    }

    private func joins(_ next: Run) -> Bool {
        guard let last = run, last.run.kind == next.kind, last.run.section == next.section else { return false }
        if next.continues { return true }
        if last.length >= Self.runLength, next.isWordEnd { return false }
        return last.run.end == next.start && last.time.duration(to: .now) < Self.runPause
    }

    /// The author moved away, so the next letter starts a new undo. A row on its way takes the page along with it,
    /// so that is no reason to end its steps.
    public func endRun() {
        if case .moving = run?.run.kind { return }
        run = nil
    }

    /// Makes several changes one undo, such as dragging words from one place to another. That is never writing. Words
    /// that came from outside the book with it are in the history as that.
    /// If the closure throws, none of them happened.
    public func together<Result>(_ name: String, at place: Place? = nil, _ body: () throws -> Result) rethrows -> Result {
        if group != nil { return try body() }
        finishComposing()
        group = (name, project, place, nil)
        run = nil
        defer {
            if let group, group.project != project {
                history.record(group.name, before: group.project, at: group.place)
                if let words = group.brought { history.countLatest(words, in: &package.writing) }
            }
            group = nil
            run = nil
        }
        do { return try body() } catch {
            if let group, group.project != project {
                let previous = project
                package.project = group.project
                schedule()
                tell(.edit, previous: previous)
            }
            throw error
        }
    }

    /// What Undo calls words that were dragged.
    public static let dragName = "Move text"

    /// Dragging words is a paste and a deletion, and AppKit makes them one after the other. The author sees one move, so it
    /// is one undo, and if one half is refused the other didn't happen either. Otherwise the words would be nowhere.
    /// - Returns: false also when something was refused, so whoever the words come from keeps them.
    public func drag(at place: Place? = nil, _ body: () -> Bool) -> Bool {
        struct Refused: Error {}
        let earlier = refusals
        return (try? together(Self.dragName, at: place) {
            let isDone = body()
            if refusals != earlier { throw Refused() }
            return isDone
        }) ?? false
    }

    public var undoName: String? { history.past.last?.name }
    public var redoName: String? { history.future.last?.name }

    @discardableResult
    public func undo() -> Bool { travel { history, project, writing in
        guard history.undo(&project, writing: &writing) else { return nil }
        return .some(history.future.last?.before)
    } }

    @discardableResult
    public func redo() -> Bool { travel { history, project, writing in
        guard history.redo(&project, writing: &writing) else { return nil }
        return .some(history.past.last?.after)
    } }

    private func travel(_ move: (inout ProjectHistory, inout Project, inout WritingHistory) -> Place??) -> Bool {
        guard isEditable, !isHeld, group == nil else { return false }
        finishComposing()
        let previous = project
        var project = previous
        guard let place = move(&history, &project, &package.writing) else { return false }
        package.project = project
        run = nil
        schedule()
        tell(.travel(place), previous: previous)
        return true
    }

    // MARK: Going to the file as it is now

    /// The file was changed by something else, and this is how it is now. Nothing waits in here, so there is no moment
    /// in which a letter could be typed and lost.
    /// - Returns: false if nothing happened. Either something here has to be kept first (`goBack`), or the new file has not
    ///   arrived far enough to say what is in it. Until it has, no save goes over it.
    @discardableResult
    public func reload(_ fresh: ProjectPackage) -> Bool {
        finishComposing()
        if hasToBeKept(before: fresh) || !fresh.canReplace(package) { return false }
        show(fresh)
        return true
    }

    /// Whether something here would be gone with this state of the file: unsaved writing, or what the author chose to keep
    /// of a part whose newer one has come after all.
    public func hasToBeKept(before fresh: ProjectPackage) -> Bool { hasUnsavedChanges || package.wouldBeLost(in: fresh) }

    /// The author chose the file over what is here, or a part they had stopped waiting for has come. What
    /// is here is saved as a version in that file first.
    ///
    /// Until that is done and nothing was written meanwhile, this session goes on from the file as it knew it before. So
    /// when this throws, or the app is gone in the middle of it, the file is still the one that something else changed:
    /// no save from here goes over it, and the writing from here is still unsaved.
    public func goBack(to fresh: ProjectPackage, keeping name: String) async throws(VersionFailure) {
        finishComposing()
        guard hasToBeKept(before: fresh) else { return show(fresh) }
        guard fresh.access == .editable, isEditable else { throw .readOnly }
        file.goBack(true)
        defer {
            file.goBack(false)
            goingBack = nil
        }
        var next = fresh
        for _ in 0..<3 {
            await flush()
            let open = package
            var copy = next, ids = IdentityMaker()
            copy.picturesInUndo = { [history] in history.pictures }
            copy.keepVersion(ofOpen: open, named: ExactString(name), at: .now, ids: &ids)
            goingBack = (copy.project, nil)
            do { try await save(copy) } catch { throw VersionFailure(error, file: package.location) }
            guard let saved = goingBack?.saved else { throw .notSaved("Nobody said that the version is saved") }
            next = saved
            finishComposing()
            // Written on while it was being saved? Then the version lacks those words, and another one is needed.
            if project == open.project { return show(next) }
        }
        throw .keptChanging
    }

    /// Whoever calls this has finished what is being composed, and only then looked whether anything is unsaved. Letters
    /// that were handed over in here would be replaced without a word.
    private func show(_ fresh: ProjectPackage) {
        let previous = project, open = package
        file.forget()
        package = fresh
        bookFile.look(at: fresh.location)
        package.keepOpenParts(of: open)
        rememberFile()
        savedProject = project
        history = ProjectHistory()
        run = nil
        // The journal begins again from this file.
        recordedProject = nil
        schedule()
        tell(.travel(nil), previous: previous)
    }

    // MARK: Parts that something is still to come for

    /// What the version is called that has what the author kept.
    public nonisolated static let keptName = "What you kept"

    /// The author doesn't want to wait for them any longer. What is here of all of them is saved as the ordinary part, and
    /// from then on it can be written in like any other. What it is now is also a version: if the one that was to come does
    /// come one day, it is shown, and this is still there.
    ///
    /// Until the save is done nothing has changed, neither here nor in the file.
    public func keepWhatIsHere(naming name: String) async throws(VersionFailure) {
        guard isEditable else { throw .readOnly }
        if isKeeping { return }
        isKeeping = true
        defer { isKeeping = false }
        finishComposing()
        var copy = await snapshot(), ids = IdentityMaker()
        // It can have come since the author last looked.
        guard copy.isWaiting else { return }
        copy.keepWhatIsHere()
        copy.keepVersion(named: ExactString(name), reason: .replaced, at: .now, ids: &ids)
        do { try await save(copy) } catch { throw VersionFailure(error, file: package.location) }
        // The next launch has to know of the decision.
        await flush()
    }

    /// The author brought something back from a version. Where something was still to come, they have decided.
    func keepWhatIsHere(broughtBackIn before: Project) {
        package.keepWhatIsHere(broughtBackIn: before)
        rememberFile()
    }

    func watchPictures(_ names: Set<AssetName>) -> PictureWatch {
        let watch = PictureWatch(names)
        watch.look(at: project)
        watches.append(watch)
        return watch
    }

    func stopWatching(_ watch: PictureWatch) { watches.removeAll { $0 === watch } }

    /// Tells the journal what the next save makes of the text, because the open book follows only after it.
    func plan(removing pictures: Set<AssetName>, from before: Project, to after: Project) async {
        let earlier = recording
        let task = Task {
            await earlier?.value
            if isClosed { return }
            await journal.plan(removing: pictures, in: journalState(), from: before, to: after)
        }
        recording = task
        await task.value
    }

    /// Whether saving is refused because the author wrote in a part that something is still to come for.
    public var isHeldUp: Bool { isEditable && package.isHeldUp }

    /// How many parts came although the author had stopped waiting for them, and whether what they kept is a version.
    public var cameAfterAll: (count: Int, isVersion: Bool)? {
        package.cameAfterAll.isEmpty ? nil : (package.cameAfterAll.count, package.hasKeptVersions)
    }

    /// What this Mac has to know about the file when the project is opened again.
    private func rememberFile() {
        if let file = package.location?.standardizedFileURL.path {
            memory.note(package, at: file)
            let pictures = package.removalsToRemember.map(\.description).sorted()
            memory.removed = memory.removed.filter { $0.file != file } + (pictures.isEmpty ? [] : [.init(file: file, pictures: pictures)])
        }
        if let state = package.wholeState { memory.wholeState = state }
    }

    // MARK: Safety

    /// For tests: the app is gone, so what was still waiting for its turn never happens.
    func vanish() {
        isClosed = true
        pending?.cancel()
    }

    private func schedule() {
        guard pending == nil, !isClosed else { return }
        pending = Task { [weak self] in
            try? await Task.sleep(for: Self.journalDelay)
            guard let self, !Task.isCancelled else { return }
            pending = nil
            await flush()
        }
    }

    /// Writes everything that changed to the journal now. Returns when it is on disk.
    public func flush() async {
        let earlier = recording
        // One after the other, each with what is newest by then, so an older state can never land last.
        let task = Task {
            await earlier?.value
            await record()
        }
        recording = task
        await task.value
    }

    private func record() async {
        if isClosed { return }
        if isMemoryUnsaved {
            isMemoryUnsaved = false
            // Losing this costs the author a scroll, not a word.
            try? memory.write(to: folders.place(project.id))
        }
        let package = self.package
        guard isEditable, recordedProject != package.project || recordedState != package.savedState else { return }
        do {
            if isUnnamed {
                // The folder says that this journal belongs to a project without a file.
                try FileManager.default.createDirectory(
                    at: folders.draftFolder(project.id), withIntermediateDirectories: true
                )
            }
            try await journal.record(journalState())
            recordedProject = package.project
            recordedState = package.savedState
            heldFromBefore = nil
            settle(.journalStopped, isGone: true)
        } catch {
            settle(.journalStopped, isGone: false)
        }
    }

    private func settle(_ kind: Trouble, isGone: Bool) {
        let changed = isGone ? trouble.remove(kind) != nil : trouble.insert(kind).inserted
        if changed { troubleHandler?() }
    }

    /// A copy to save in the background, already in the journal, so that a crash during the save finds its way back.
    public func snapshot() async -> ProjectPackage {
        await flush()
        return copy()
    }

    private func copy() -> ProjectPackage {
        var copy = package
        copy.picturesInUndo = { [history] in history.pictures }
        return copy
    }

    /// The same at once, for AppKit. A save has to begin in the call that asks for it: one that comes back later is not let in
    /// again, and closing the window waits for it with the whole app.
    public func copyToSave() -> CopyToSave {
        let state = journalState(), draft = isUnnamed ? folders.draftFolder(project.id) : nil
        let recording = Task.detached(priority: .userInitiated) { [journal, isEditable, isClosed] in
            guard isEditable, !isClosed else { return }
            // The folder says that this journal belongs to a project without a file.
            if let draft { try? FileManager.default.createDirectory(at: draft, withIntermediateDirectories: true) }
            // If this fails, the next `flush` fails as well, and says so.
            try? await journal.record(state)
        }
        return CopyToSave(package: copy(), recording: recording)
    }

    /// What the journal is to have, and which of two was taken later.
    private func journalState() -> JournalKeeper.State {
        journalTurn += 1
        return JournalKeeper.State(turn: journalTurn, package: package, url: isUnnamed ? nil : package.location)
    }

    /// Whether everything here would survive if the app were gone now: it is in the file or in the journal, also in the
    /// one from before.
    public var isSafe: Bool {
        !isEditable || isAllInFile || recordedProject == project && !trouble.contains(.journalStopped)
            || heldFromBefore == project || isUnnamed && isBlank
    }

    /// The project's file is in the Trash, where it would go with everything else.
    public var isInTrash: Bool { !isUnnamed && package.location.map(LibraryLook.isInTrash) == true }

    /// Writes a copy that this project doesn't go on in.
    public func fileForCopy() -> FileKeeper { FileKeeper(folders) }

    func hold(_ isHeld: Bool) {
        if isHeld, !self.isHeld { finishComposing() }
        self.isHeld = isHeld
    }

    /// Takes note of a save that is done. The author may have written on since the copy was made.
    /// - Parameter isNamed: the file is where the author put it.
    public func saved(_ saved: ProjectPackage, isNamed: Bool) {
        if goingBack?.project == saved.project {
            // Not what is open here. `goBack` says when it is.
            goingBack?.saved = saved
            return
        }
        // A chapter that arrived takes the place of what stood in for it, also on the page.
        if package.hasArrivals(in: saved) { finishComposing() }
        let previous = project, known = package.lateParts, earlierState = package.savedState
        package.adoptFile(of: saved)
        // Chapters that arrived while the project was open. An undo must not take them out again.
        let late = package.lateParts.subtracting(known)
        if !late.isEmpty { history.takeIn { [package] in package.addLateParts(late, to: &$0) } }
        savedProject = saved.project
        rememberFile()
        fileState = .there
        // The journal now has to start from the new file, even if nothing is typed again.
        schedule()
        if isNamed, isUnnamed, let url = saved.location { folders.noteNamed(project.id, at: url, state: earlierState) }
        if isNamed, let url = saved.location { note(url) }
        if isNamed, isUnnamed {
            isUnnamed = false
            // Only now, because the journal says by itself which file it is for.
            try? FileManager.default.removeItem(at: folders.draftFolder(project.id))
        }
        if project != previous { tell(.edit, previous: previous) }
    }

    private func note(_ url: URL) {
        // If this can't be written, the next record sees to it.
        guard !isClosed else { return }
        if let journalFolder { try? JournalClaims.note(url, in: journalFolder) }
        // The author can have thrown one away in the library meanwhile.
        for folder in unsettledJournals where !JournalClaims.isEmpty(folder) { try? JournalClaims.note(url, in: folder) }
    }

    /// Saves a project that has no name yet among the app's own files, away from the main thread.
    public func saveUnnamed() async throws {
        guard isUnnamed, isEditable else { return }
        try await saveUnnamed(await self.snapshot())
    }

    private func saveUnnamed(_ snapshot: ProjectPackage) async throws { savedUnnamed(try await writingUnnamed(snapshot).value) }

    /// The same for AppKit, which may keep the main thread waiting until it is done. Whoever calls this brings the end of it there
    /// in the way AppKit has for that, and hands it to `savedUnnamed`. Nil if there is nothing to save this way.
    public func startSavingUnnamed() -> Task<ProjectPackage, any Error>? {
        guard isUnnamed, isEditable else { return nil }
        let copy = copyToSave()
        return writingUnnamed(copy.package, after: copy.recording)
    }

    private func writingUnnamed(_ copy: ProjectPackage, after recording: Task<Void, Never>? = nil) -> Task<ProjectPackage, any Error> {
        let url = folders.draftFile(project.id), file = self.file
        return Task.detached(priority: .utility) {
            await recording?.value
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            return try file.write(copy, to: url, isNewPlace: false)
        }
    }

    public func savedUnnamed(_ result: ProjectPackage) {
        // Given a name while this was being written: that file is the one that counts.
        if isUnnamed, !isClosed { saved(result, isNamed: false) }
    }

    /// The Finder moved or renamed the file while it is open. Versions and pictures are read from there now.
    public func fileMoved(to url: URL) {
        if let old = package.location, old.standardizedFileURL.path != url.standardizedFileURL.path {
            memory.move(from: old.standardizedFileURL.path, to: url.standardizedFileURL.path)
            KeptParts(project.id, at: old, in: folders).move(to: KeptParts(project.id, at: url, in: folders))
        }
        package.moved(to: url)
        file.moved(to: url)
        bookFile.look(at: url)
        note(url)
    }

    /// Saves one exact copy wherever this project's file is, named or not.
    func save(_ copy: ProjectPackage) async throws {
        if isUnnamed { return try await saveUnnamed(copy) }
        if let saveFile { return try await saveFile(copy) }
        guard let url = package.location else { throw PackageError.fileIsGone }
        let file = self.file
        let result = try await Task.detached { try file.write(copy, to: url, isNewPlace: false) }.value
        if !isClosed { saved(result, isNamed: true) }
    }

    /// The project is no longer open. What is not in its file stays in the journal, and what could never get into its
    /// file, because that is gone, becomes a project without a name. So everything is offered again.
    /// - Parameters:
    ///   - discarding: the author said that they do not want to keep a project they never named. It goes to the Trash.
    ///   - isQuitting: the project comes back at the next launch, so whatever has to be settled can wait until then.
    /// - Returns: the project that was made of writing whose file is gone.
    @discardableResult
    public func close(discarding: Bool = false, isQuitting: Bool = false) async -> ProjectID? {
        if isClosed { return nil }
        hold(true)
        pending?.cancel()
        pending = nil
        await flush()
        isClosed = true
        if isUnnamed { return await closeUnnamed(discarding) }
        await lookForFile()
        // Also with everything saved: the file that had it is gone, so this is the last there is of it.
        if fileState == .gone, !isQuitting, !isBlank {
            let apart = await Task.detached { [package, folders] in try? OpenedProject.setApart(package, folders: folders) }.value
            await finishClosers()
            await journal.close(removing: apart != nil, isLastCopy: true)
            return apart
        }
        await finishClosers()
        await journal.close(removing: isAllInFile, isLastCopy: fileState == .gone && !isBlank)
        return nil
    }

    private func closeUnnamed(_ discarding: Bool) async -> ProjectID? {
        var isOver = isBlank
        if !isOver, discarding {
            isOver = await Task.detached { [package, file, folders] in
                // If it can't go to the Trash, it stays among the projects without a name.
                (try? OpenedProject.throwAway(package, file, folders: folders, trash: folders.throwAway)) ?? false
            }.value
        }
        await finishClosers()
        await journal.close(removing: isOver || package.savedState != nil && isAllInFile)
        if isOver {
            folders.forgetUnnamed(project.id)
            Readings.forget(project.id, in: folders)
        }
        return nil
    }

    /// Nothing the author wrote depends on what happens here.
    private func finishClosers() async {
        // Side by side, so one that hangs takes no time from the others.
        let finishing = closers.filter { $0.owner() != nil }.map { closer in Task { await closer.finish() } }
        closers = []
        if finishing.isEmpty { return }
        let all = Task { for one in finishing { await one.value } }
        let limit = closingLimit
        let isInTime = await withCheckedContinuation { (answer: CheckedContinuation<Bool, Never>) in
            var isAnswered = false
            func say(_ isInTime: Bool) {
                if isAnswered { return }
                isAnswered = true
                answer.resume(returning: isInTime)
            }
            let clock = Task {
                try? await Task.sleep(for: limit)
                say(false)
            }
            Task {
                await all.value
                say(true)
                clock.cancel()
            }
        }
        if isInTime { return }
        for one in finishing { one.cancel() }
        Readings.note(late: all, for: project.id, in: folders)
    }
}
