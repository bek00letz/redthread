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
            /// One row of the sidebar goes up or down step by step.
            case moving(Moved)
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

    /// What the window remembers. Changing it is cheap; it reaches the disk with the journal.
    public var memory: WindowMemory {
        didSet { if memory != oldValue { isMemoryUnsaved = true; schedule() } }
    }

    /// Set by the document, so that AppKit knows of every save. It writes exactly this copy to the project's file,
    /// tells the session through `saved`, and throws what `FileKeeper` threw. Without it the session writes itself.
    public var saveFile: ((ProjectPackage) async throws -> Void)?

    /// Which day it is where the author is. Tests bring their own.
    public var clock = WritingClock()

    private var ids: IdentityMaker
    private let journal: JournalKeeper
    private var finishers: [(owner: () -> AnyObject?, finish: () -> Void)] = []
    private var isFinishing = false
    private var observers: [(owner: () -> AnyObject?, tell: (Change) -> Void)] = []
    private var troubleHandler: (() -> Void)?
    /// The project as its file has it, or as it was when it was new and empty.
    private var savedProject: Project?
    private var recordedProject: Project
    private var recordedState: String?
    private var recording: Task<Void, Never>?
    private var isMemoryUnsaved = false
    private var pending: Task<Void, Never>?
    private var isClosed = false
    private var run: (run: Run, length: Int, time: ContinuousClock.Instant)?
    private var group: (name: String, project: Project, place: Place?)?

    /// The longest a change waits before it is written to the journal.
    public static let journalDelay = Duration.milliseconds(500)
    /// A pause this long ends a run of typing.
    static let runPause = Duration.seconds(4)
    /// After this many characters a run ends at the next space, so one undo never takes back a whole page.
    static let runLength = 120

    /// - Parameter recoveredName: what Undo calls going back to the last save after a crash.
    public init(
        _ opened: OpenedProject, recoveredName: String = "Recovered writing", ids: IdentityMaker = IdentityMaker()
    ) {
        package = opened.package
        isOnlyLooking = false
        isTrial = false
        owner = nil
        recovery = opened.recovery
        isUnnamed = opened.isUnnamed
        memory = opened.memory
        folders = opened.folders
        file = FileKeeper(safeFolder: opened.folders.arriving)
        journal = JournalKeeper(opened.journal)
        recordedProject = opened.package.project
        recordedState = opened.package.savedState
        self.ids = ids
        savedProject = opened.isNew || opened.package.savedState != nil ? opened.package.project : nil
        if case .broughtBack(let saved) = opened.recovery {
            savedProject = saved
            // Going back to the last save is an ordinary undo, so it can itself be undone.
            history.record(recoveredName, before: saved)
        }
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
        looked = project
        package = ProjectPackage(project: project)
        isOnlyLooking = !isTrial
        self.isTrial = isTrial
        recovery = .nothing
        isUnnamed = true
        memory = WindowMemory()
        self.folders = folders
        file = FileKeeper(safeFolder: folders.arriving)
        journal = JournalKeeper(nil)
        recordedProject = project
        ids = IdentityMaker()
        savedProject = project
        isClosed = true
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

    private func finishComposing() {
        // What is handed over now is a change as well.
        if isFinishing { return }
        isFinishing = true
        defer { isFinishing = false }
        finishers.removeAll { $0.owner() == nil }
        for finisher in finishers { finisher.finish() }
    }

    public func onTrouble(_ tell: @escaping () -> Void) { troubleHandler = tell }

    private func tell(_ cause: Change.Cause, previous: Project) {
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
    ///   - pictures: the files of the pictures the change brings along. The project keeps each once, however often it is
    ///     brought, and undoing the change leaves the file for Redo and for older versions.
    @discardableResult
    public func change(
        _ name: String, run: Run? = nil, at place: Place? = nil, isWriting: Bool = false, bringing pictures: [AssetName: Data] = [:],
        _ body: (inout Project, inout IdentityMaker) throws -> Place?
    ) throws -> Place? {
        try change(name, run: run, at: place, isWriting: isWriting, bringing: pictures, jotting: nil, body)
    }

    /// - Parameter owner: whose note in the author's head changes. It isn't writing, and still work on that scene.
    @discardableResult
    func change(
        _ name: String, run: Run?, at place: Place?, isWriting: Bool, bringing pictures: [AssetName: Data] = [:], jotting owner: NoteOwner?,
        _ body: (inout Project, inout IdentityMaker) throws -> Place?
    ) throws -> Place? {
        guard isEditable else { throw PackageError.readOnly }
        finishComposing()
        let previous = project
        var changed = previous
        let after = try body(&changed, &ids)
        guard changed != previous else { return after }
        for (name, data) in pictures { _ = try package.addPicture(data, fileExtension: name.fileExtension) }
        package.project = changed
        if group == nil {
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
        }
        if isWriting || owner != nil { rememberWork(at: after, jotting: owner) }
        if let run {
            let length = (self.run?.length ?? 0) + abs(run.end - run.start)
            self.run = (run, length, .now)
        } else {
            self.run = nil
        }
        schedule()
        tell(.edit, previous: previous)
        return after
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

    /// Makes several changes one undo, such as dragging words from one place to another. That is never writing.
    public func together<Result>(_ name: String, at place: Place? = nil, _ body: () throws -> Result) rethrows -> Result {
        if group != nil { return try body() }
        finishComposing()
        group = (name, project, place)
        run = nil
        defer {
            if let group, group.project != project { history.record(group.name, before: group.project, at: group.place) }
            group = nil
            run = nil
        }
        return try body()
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
        guard isEditable, group == nil else { return false }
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

    /// The file was changed by something else and nothing here was unsaved, so this is now the project.
    public func reload(_ opened: OpenedProject) async {
        finishComposing()
        let previous = project
        await opened.discardJournal()
        file.forget()
        package = opened.package
        savedProject = package.project
        history = ProjectHistory()
        run = nil
        recordedProject = package.project
        recordedState = package.savedState
        try? await journal.reset(to: package)
        tell(.travel(nil), previous: previous)
    }

    // MARK: Safety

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
            try await journal.record(package)
            recordedProject = package.project
            recordedState = package.savedState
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
        return package
    }

    /// Takes note of a save that is done. The author may have written on since the copy was made.
    /// - Parameter isNamed: the file is where the author put it.
    public func saved(_ saved: ProjectPackage, isNamed: Bool) {
        package.adoptFile(of: saved)
        savedProject = saved.project
        // The journal now has to start from the new file, even if nothing is typed again.
        schedule()
        if isNamed, let url = saved.location { Task { [journal] in await journal.note(url) } }
        if isNamed, isUnnamed {
            isUnnamed = false
            try? FileManager.default.removeItem(at: folders.draftFolder(project.id))
        }
    }

    /// Saves a project that has no name yet among the app's own files, away from the main thread.
    public func saveUnnamed() async throws {
        guard isUnnamed, isEditable else { return }
        try await saveUnnamed(await self.snapshot())
    }

    private func saveUnnamed(_ snapshot: ProjectPackage) async throws {
        let url = folders.draftFile(project.id), file = self.file
        let result = try await Task.detached(priority: .utility) {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            return try file.write(snapshot, to: url, isNewPlace: false)
        }.value
        // Given a name while this was being written: that file is the one that counts.
        if isUnnamed, !isClosed { saved(result, isNamed: false) }
    }

    /// The Finder moved or renamed the file while it is open. Versions and pictures are read from there now.
    public func fileMoved(to url: URL) { package.moved(to: url) }

    /// Saves one exact copy wherever this project's file is, named or not.
    func save(_ copy: ProjectPackage) async throws {
        if isUnnamed { return try await saveUnnamed(copy) }
        if let saveFile { return try await saveFile(copy) }
        guard let url = package.location else { throw PackageError.fileIsGone }
        let file = self.file
        let result = try await Task.detached { try file.write(copy, to: url, isNewPlace: false) }.value
        if !isClosed { saved(result, isNamed: true) }
    }

    /// The project is no longer open.
    /// - Parameter discarding: the author chose not to keep a project they never named.
    public func close(discarding: Bool = false) async {
        if isClosed { return }
        pending?.cancel()
        pending = nil
        await flush()
        isClosed = true
        await journal.close(removing: discarding || !hasUnsavedChanges)
        // The words in there are the author's too, and they chose not to keep them.
        if isUnnamed, discarding { try? FileManager.default.removeItem(at: folders.arrival(project.id)) }
        if isUnnamed, discarding || package.savedState == nil && !hasUnsavedChanges {
            try? FileManager.default.removeItem(at: folders.draftFolder(project.id))
            try? FileManager.default.removeItem(at: folders.place(project.id))
        }
    }
}

extension OpenedProject {
    /// Gives up the journal claimed while opening, for a file that was already open.
    func discardJournal() async {
        await JournalKeeper(journal).close(removing: true)
    }
}
