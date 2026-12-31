import Darwin
import Foundation
import ProjectModel

public enum PackageError: Error, Hashable, Sendable {
    /// There is no project at this address.
    case notAProject
    /// Opened for reading only, for the reason in `access`.
    case readOnly
    /// The file changed since it was opened, here or on another Mac. Nothing was written.
    case changedOnDisk
    /// The file was moved or deleted while open. Nothing was written.
    case fileIsGone
    /// Something else is already at this address.
    case somethingElseIsThere
    /// The new copy did not read back the same. The old file was not touched.
    case didNotReadBack([String])
    /// The project has no file yet.
    case neverSaved
    case noSuchVersion
    case noSuchPicture
    /// The author took it out of every version, or nothing had used it for a long time.
    case pictureWasRemoved
    /// Files were still coming in while the new copy was made. Nothing was written, and trying again helps.
    case stillArriving
}

/// A project as a file: a folder the Finder shows as one document.
///
/// The project itself is a plain value. This adds what only matters on disk: pictures, versions,
/// files this version does not know, parts that could not be read, and the state the file was in.
///
/// **Nothing is removed or replaced that was not read first.** For every part the package knows how the file was when
/// it was last read or written. A save goes by that, part by part:
///
/// | On disk now | What a save does |
/// |---|---|
/// | As it was read | It is replaced, or removed if the author deleted it |
/// | Not as it was read | The save is refused, because someone else changed it |
/// | Never read, and readable by now | It is taken into the project (`takeIn`) |
/// | Never read, and still not readable | It is carried along untouched |
///
/// The files of a project that another Mac saved arrive one by one, in any order. Whether something is still to come for
/// a part is one fact, and it is read off the file: **the list announces a fingerprint, and what is there isn't that**
/// (`announced`). It doesn't matter whether the part is missing, can't be read, or is still the older one, nor how the
/// project came to be open. Until it comes, something stands in for it: the older one from the file, or what this Mac
/// last had (`settle`). A save leaves that part alone (`partsToLeave`), because nobody here has read the words that are on
/// their way. If the author wrote in it, the save is refused.
public struct ProjectPackage: Sendable {
    public enum Access: Hashable, Sendable {
        case editable
        case readOnly(Reason)

        public enum Reason: Hashable, Sendable {
            case newerFormat(FormatVersion)
            /// Without the manifest there is no telling which version wrote the file.
            case unreadableManifest
            /// The order of the project is lost. Its sections are all under Not placed.
            case unreadableProject
        }

        /// Whether a copy can be made of it that can be written in. A newer format could lose its meaning on the way.
        public var canBeCopied: Bool {
            switch self {
            case .editable, .readOnly(.unreadableManifest), .readOnly(.unreadableProject): true
            case .readOnly(.newerFormat): false
            }
        }
    }

    public var project: Project
    /// How much was written when. Beside the project, not in it: no undo or version takes it back, and a change
    /// to it alone is no reason to save. It goes along whenever the project is saved.
    public var writing = WritingHistory()
    public private(set) var access: Access
    /// What the author should know about how the file was found.
    public package(set) var notices: [Notice]
    public private(set) var format: FormatVersion
    public private(set) var location: URL?

    private var newAssets: [AssetName: Data] = [:]
    /// Tells one time a picture was added from another. The name is the same each time.
    private var added: [AssetName: UUID] = [:]
    /// Of the pictures that saves have dealt with, by writing them or by leaving them out.
    private var settled: [AssetName: UUID] = [:]
    /// Pictures the author chose to remove, until the save that does it. See `PictureRoom.swift`.
    var leaving: Set<AssetName> = []
    /// Finds the pictures that Undo and Redo can bring back, for the copy that is about to be saved. Without it nobody
    /// knows, and no picture goes.
    public var picturesInUndo: (@Sendable () -> Set<AssetName>)?
    /// Asked at the last moment before pictures leave the file: whether the open book shows one of them again.
    public var isShownAgain: (@Sendable () -> Bool)?
    /// Asked at the last moment before the new file takes the place of the old one. If this save isn't wanted any more, it
    /// ends with a `CancellationError`, and the old file has not been touched.
    public var isStillWanted: (@Sendable () -> Bool)?
    /// Pictures that another book removed for good, whose places were pasted here. A save writes them down as removed for
    /// as long as this book or one of its versions shows such a place (`PictureRoom.swift`).
    package internal(set) var removedElsewhere: Set<AssetName> = []
    /// The pictures that were taken out for good, as the manifest has them.
    private(set) var removedPictures: Set<AssetName> = []
    private var newVersionFiles: [String: Data] = [:]
    /// What the versions kept here need of the format, even if the book itself needs less.
    private var least = FormatVersion.withoutNews
    /// Files that were read into the project. Once read, the project decides whether they stay.
    private var owned: Set<String> = []
    private(set) var damaged: Set<String> = []
    /// How every file on disk was when it was read or written.
    private var entries: [String: Manifest.Entry] = [:]
    /// What the manifest says of every file. Of one that cannot be read, nothing else is known.
    private(set) var listed: [String: Manifest.Entry] = [:]
    /// Files of the project that were not there when it was opened. An empty one is never written in their place,
    /// so they go on being reported until they are back.
    private(set) var absent: Set<String> = []
    /// Parts that could be read only after the project was opened, and are in it since.
    private var late: [String: Arrival] = [:]
    /// What stands in for a part that is still to come: the older one that is in the file, or what was open here.
    private(set) var standIns: [String: StandIn] = [:]
    /// Parts of which the author said that what is here counts, with the fingerprint of the one that was announced then.
    public private(set) var passedOver: [String: String] = [:]
    /// What landed on one of them since. The very same file can land once more, on whatever was written after it.
    public private(set) var landed: [String: String] = [:]
    /// The parts of which something landed in place of what the author had, and is in the project now.
    public private(set) var cameAfterAll: [String: String] = [:]
    /// The fingerprint of what was here last in place of each of those, as far as this Mac knows.
    private var keptMarks: [String: String] = [:]
    /// Whether this Mac has read every part that the list names, now or earlier. Then nothing unseen is to come, whatever
    /// became of the files since.
    private var hasReadAll = false
    /// The saved state, if this Mac has read all of it.
    public var wholeState: String? { hasReadAll ? savedState : nil }
    var manifestExtras = JSONObject() { didSet { removedPictures = Set(pictureRecords.removed.keys) } }
    /// Tells one saved state from another. Nil until the project is first saved.
    public private(set) var savedState: String?

    public init(project: Project) {
        self.project = project
        access = .editable
        notices = []
        format = .withoutNews
    }

    /// Everything saving and the journal write for the author, as files.
    package var parts: [String: JSON] {
        var parts = ProjectParts.encode(project).merging(ProjectParts.encode(writing)) { part, _ in part }
        for path in absent where !Self.holdsAnything(in: path, of: project) { parts[path] = nil }
        return parts
    }

    struct StandIn {
        /// As it was when it took that place. As long as it is the same, the author did not write in it.
        let part: JSON
        let fingerprint: String

        init(_ part: JSON) {
            self.part = part
            fingerprint = sha256(part.data)
        }

        /// The author wrote in it, and only the fingerprint of what it was before is still known.
        init(writtenIn fingerprint: String) {
            part = .null
            self.fingerprint = fingerprint
        }
    }

    private struct Arrival {
        let part: JSON
        /// What it took the place of.
        let standIn: JSON?
    }

    private static func holdsAnything(in path: String, of project: Project) -> Bool {
        let empty = Project(id: project.id)
        return switch path {
        case PartPath.story: ProjectParts.storyPart(project) != ProjectParts.storyPart(empty)
        case PartPath.decisions: ProjectParts.decisionsPart(project) != ProjectParts.decisionsPart(empty)
        case PartPath.board: project.board?.isEmpty == false
        default: true
        }
    }

    /// The fingerprint of every part as it was when it was read into the project or written from it.
    package var readState: [String: String] {
        owned.reduce(into: [:]) { $0[$1] = entries[$1]?.fingerprint }
    }

    /// What `savedState` would be if the file had these parts in place of its own.
    package func savedState(with parts: [String: JSON]) -> String {
        var files = listed.filter { !ProjectParts.isPart($0.key) }
        for (path, part) in parts {
            let data = part.data
            files[path] = Manifest.Entry(bytes: data.count, fingerprint: sha256(data))
        }
        return sha256(Manifest(format: format, project: project.id, files: files, extras: manifestExtras).json.data)
    }

    /// How every file was when the project was opened or last saved.
    package var filesOnDisk: [String: String] { entries.mapValues(\.fingerprint) }
    package var filesListed: [String: String] { listed.mapValues(\.fingerprint) }
    package var unreadableFiles: Set<String> { damaged }
    /// The fingerprints of the parts that stand in for one that is still to come.
    package var standInState: [String: String] { standIns.mapValues(\.fingerprint) }

    package init(project: Project, notices: [Notice]) {
        self.init(project: project)
        self.notices = notices
    }
}

// MARK: - Opening

extension ProjectPackage {
    public static func open(_ url: URL) throws -> ProjectPackage {
        try finishInterruptedMove(to: url)
        return try read(url)
    }

    private static func read(_ url: URL) throws -> ProjectPackage {
        let listing = try Listing(url)
        guard listing.files.contains(PartPath.manifest) || listing.files.contains(PartPath.project)
                || listing.files.contains(where: { PartPath.section(from: $0) != nil })
        else { throw PackageError.notAProject }

        var notices: [Notice] = []
        var access = Access.editable
        var manifest: Manifest?
        var savedState: String?
        do {
            let data = try listing.data(PartPath.manifest)
            savedState = sha256(data)
            manifest = try Manifest(json: JSON(data: data))
        } catch {
            access = .readOnly(.unreadableManifest)
            notices.append(Notice(
                listing.files.contains(PartPath.manifest) ? .damaged : .missing, PartPath.manifest,
                detail: String(describing: error)
            ))
        }
        if let format = manifest?.format, format.major > FormatVersion.current.major {
            access = .readOnly(.newerFormat(format))
        }

        var parts: [String: Result<JSON, any Error>] = [:], older: Set<String> = []
        var entries: [String: Manifest.Entry] = [:]
        var damagedPictures: Set<String> = []
        for path in listing.files where path != PartPath.manifest {
            let known = manifest?.files[path]
            // Pictures can be large, and their names already are their fingerprints. Only their size is
            // checked here, their bytes by `checkPictures`.
            let picture = PartPath.assetName(from: path)
            if let picture, let known, known.fingerprint == picture.fingerprint, listing.size(path) == known.bytes {
                entries[path] = known
                continue
            }
            let result = Result { try listing.data(path) }
            if case .success(let data) = result {
                let entry = Manifest.Entry(bytes: data.count, fingerprint: sha256(data))
                entries[path] = entry
                if let picture, picture.fingerprint != entry.fingerprint {
                    damagedPictures.insert(path)
                    notices.append(Notice(.damaged, path))
                } else if let known, known != entry {
                    let isAwaited = canBeAwaited(path)
                    if isAwaited { older.insert(path) }
                    notices.append(Notice(isAwaited ? .notAsListed : .changedOutside, path))
                }
            }
            if ProjectParts.isPart(path) { parts[path] = result.flatMap { data in Result { try JSON(data: data) } } }
        }

        let decoded = ProjectParts.decode(
            parts, fallbackID: manifest?.project ?? ProjectID(UUID()), standIns: older
        )
        let history = ProjectParts.decodeWriting(parts)
        let found = decoded.notices + history.notices
        let damaged = Set(found.filter { $0.kind == .damaged }.map(\.path))
        notices.removeAll { $0.kind == .notAsListed && damaged.contains($0.path) }
        notices += found
        if decoded.notices.contains(where: {
            $0.path == PartPath.project && ($0.kind == .damaged || $0.kind == .missing)
        }), access == .editable {
            access = .readOnly(.unreadableProject)
        }

        let reported = Set(notices.map(\.path))
        let onDisk = Set(listing.files)
        for path in (manifest?.files.keys.sorted() ?? []) where !onDisk.contains(path) && !reported.contains(path) {
            notices.append(Notice(.missing, path))
        }
        for path in listing.files where path.hasPrefix(PartPath.setAside) {
            notices.append(Notice(.setAside, path))
        }

        var package = ProjectPackage(project: decoded.project)
        package.writing = history.writing
        package.access = access
        package.notices = notices
        package.format = manifest?.format ?? .withoutNews
        package.location = url
        package.owned = Set(parts.keys).subtracting(damaged)
        package.damaged = damaged.union(damagedPictures)
        package.entries = entries
        package.listed = manifest?.files ?? [:]
        package.absent = Set([PartPath.story, PartPath.decisions]).subtracting(parts.keys)
        for path in older.subtracting(damaged) { package.standIns[path] = StandIn(package.current(path)) }
        package.manifestExtras = manifest?.extras ?? JSONObject()
        package.savedState = savedState
        package.noteWhetherWhole()
        for name in package.missingPictures().sorted(by: { $0.description < $1.description })
        where !package.notices.contains(where: { $0.path == PartPath.asset(name) }) {
            package.notices.append(Notice(.missing, PartPath.asset(name)))
        }
        return package
    }

    /// Lets go of the file, for example because it was deleted. The next save writes a new one.
    /// Only what is in memory comes along.
    public mutating func detach() {
        location = nil
        savedState = nil
        entries = [:]
        listed = [:]
        absent = []
        owned = []
        damaged = []
        standIns = [:]
        passedOver = [:]
        landed = [:]
        keptMarks = [:]
        hasReadAll = false
    }

    /// Takes over the file of a copy of this package that was saved in the background, while writing went on
    /// here. The project stays as it is now, and gets the parts that only became readable with that save. Pictures
    /// and versions added since are still waiting to be saved.
    public mutating func adoptFile(of saved: ProjectPackage) {
        let missed = saved.late.filter { late[$0.key]?.part != $0.value.part }
        location = saved.location
        savedState = saved.savedState
        format = saved.format
        access = saved.access
        notices = saved.notices
        owned = saved.owned
        damaged = saved.damaged
        entries = saved.entries
        listed = saved.listed
        absent = saved.absent
        standIns = saved.standIns
        hasReadAll = saved.hasReadAll
        // What the author decided here is still to be saved.
        passedOver = saved.passedOver.merging(passedOver) { _, mine in mine }
            .filter { listed[$0.key]?.fingerprint != $0.value || entries[$0.key] != listed[$0.key] }
        landed.merge(saved.landed) { _, new in new }
        cameAfterAll.merge(saved.cameAfterAll) { _, new in new }
        noteKept(saved.keptMarks)
        manifestExtras = saved.manifestExtras
        late.merge(saved.late) { _, new in new }
        for (path, new) in missed.sorted(by: { $0.key < $1.key })
        where takeIn(new.part, from: path, insteadOf: new.standIn) == .differs {
            // Something else came to stand there meanwhile. The one from the file is in the version with that file.
            var ids = IdentityMaker()
            keepVersion(of: saved.project, named: "", reason: .replaced, at: .now, ids: &ids)
        }
        // One that was added again since stays, even if that file has it: a save already on its way could take it out.
        settled = saved.settled
        newAssets = newAssets.filter { name, _ in added[name] == nil || settled[name] != added[name] }
        added = added.filter { newAssets[$0.key] != nil }
        newVersionFiles = newVersionFiles.filter { saved.entries[$0.key] == nil }
    }

    /// Whether adopting the file of a saved copy brings parts that are not here yet.
    public func hasArrivals(in saved: ProjectPackage) -> Bool {
        saved.late.contains { late[$0.key]?.part != $0.value.part }
    }

    /// The files that could be read only after the project was opened, and are in the project since.
    public var lateParts: Set<String> { Set(late.keys) }

    /// Adds them to a state of the project from before they could be read, such as one that Undo goes back to.
    public func addLateParts(_ wanted: Set<String>, to project: inout Project) {
        for (path, new) in late.sorted(by: { $0.key < $1.key }) where wanted.contains(path) {
            _ = Self.takeIn(new.part, from: path, insteadOf: new.standIn, to: &project)
        }
    }

    /// Whether anything is kept that is not in the project as it is now.
    public var hasVersions: Bool {
        entries.keys.contains { $0.hasPrefix(PartPath.versions) } || !newVersionFiles.isEmpty
    }

    /// Tells the package its file was moved or renamed while open.
    public mutating func moved(to url: URL) {
        if location != nil { location = url }
    }
}

extension Project {
    /// Makes this project what it was in a version. A version made while a chapter could not be read lists it and has no
    /// words for it, and one made without the story says nothing of it. Such a part stays as it is now. What the
    /// version doesn't mention at all wasn't in the project then, and goes.
    public mutating func goBack(to old: Project, asIn version: ProjectVersion) {
        let mine = ProjectParts.encode(self), id = self.id, board = old.board ?? self.board
        // The board is the same, and `goBack(to:)` has the rule for it.
        let gaps = old.outline.all.filter { old.sections[$0] == nil }.map(PartPath.section)
            + [PartPath.story, PartPath.decisions].filter { version.parts[$0] == nil }
        let kept = mine.filter { gaps.contains($0.key) }
        guard !kept.isEmpty else { return goBack(to: old) }
        self = ProjectParts.decode(
            ProjectParts.encode(old).merging(kept) { _, now in now }.mapValues { .success($0) }, fallbackID: id
        ).project
        self.id = id
        self.board = board
    }
}

// MARK: - A file whose parts are still arriving

extension ProjectPackage {
    /// The one comparison that says whether something is still to come for a file of this project: the list of files names
    /// a fingerprint, and what is there isn't that.
    func isToCome(_ path: String, there: Manifest.Entry?) -> Bool { listed[path].map { $0 != there } ?? false }

    /// What is still to come for a part. Nil if nothing is.
    private func announced(_ path: String) -> String? {
        guard Self.canBeAwaited(path), isToCome(path, there: entries[path]) else { return nil }
        return listed[path]?.fingerprint
    }

    /// Every part that something is still to come for.
    package var awaited: Set<String> { Set(listed.keys.filter { announced($0) != nil }) }

    /// The writing history only counts words. Two of the same year are added up, so neither has to wait for the other.
    private static func canBeAwaited(_ path: String) -> Bool {
        ProjectParts.isPart(path) && PartPath.historyYear(from: path) == nil
    }

    /// Parts that belong to this file and that it could not give: they are on their way, or damaged. A part that
    /// nothing in the file mentions is not one of them. It was deleted.
    private var gaps: Set<String> {
        let sections = project.outline.all.filter { project.sections[$0] == nil }.map(PartPath.section)
        return Set(listed.keys).union(damaged).filter { ProjectParts.isPart($0) && !owned.contains($0) }
            .union(absent).union(sections)
    }

    /// The gaps that nothing stands in for.
    package var openGaps: Set<String> { gaps.subtracting(standIns.keys) }

    /// Whether this can be shown in place of the same project that is open here. A file without its list of parts or
    /// its order can't say which chapters there are. One from a newer version can't be written in, so what stood in for
    /// its missing parts could never be saved.
    public func canReplace(_ open: ProjectPackage) -> Bool {
        guard open.access == .editable else { return true }
        return switch access {
        case .editable: true
        case .readOnly(.newerFormat): gaps.isEmpty
        case .readOnly: false
        }
    }

    /// Keeps what is open here of every part this file has and can't give yet. A part it doesn't mention stays away.
    public mutating func keepOpenParts(of open: ProjectPackage) {
        guard open.project.id == project.id else { return }
        fillGaps { Self.part($0, of: open.project, open.writing) }
        cameAfterAll = open.cameAfterAll
        keptMarks = open.keptMarks
        landed = open.landed
        passOver(open.passedOver)
        let mine = Dictionary(open.keptParts.map { ($0.path, $0.mark) }) { _, new in new }
        for path in open.watched {
            guard case .part(let mark) = standing(path), mark != open.entries[path]?.fingerprint, mark != mine[path] else { continue }
            noteLanding(of: mark, on: path, wasDecided: open.passedOver[path] != nil, insteadOf: mine[path])
        }
        settle(knowing: open.readState)
        if let state = open.wholeState { settle(knowingWhole: state) }
        takeRemovals(open.removedPictures.union(open.removedElsewhere))
    }

    /// Ends the waiting for everything this Mac had already read. The part and the list arrive in any order, so when they
    /// differ, either can be the later one. What this Mac last read of the part tells:
    ///
    /// | What it last read is | So |
    /// |---|---|
    /// | the announced one | Nothing unseen is to come. Whatever is there now came later and counts, and if nothing is, what is here can be written |
    /// | anything else, or nobody knows | The announced one may still be to come, and nothing is written in its place |
    package mutating func settle(knowing read: [String: String]) {
        for path in awaited {
            guard announced(path) == read[path] ?? standIns[path]?.fingerprint else { continue }
            if owned.contains(path) {
                makeOrdinary(path)
                notices.removeAll { $0.path == path && $0.kind == .notAsListed }
                notices.append(Notice(.changedOutside, path))
            } else if Self.part(path, of: project, writing) != nil {
                makeOrdinary(path)
            }
        }
    }

    /// The same for a project that was closed meanwhile.
    /// - Parameter state: the last `wholeState` this Mac knew. If the list is still that one, this Mac has read everything
    ///   it announces, so whatever differs from it came later.
    public mutating func settle(knowingWhole state: String) {
        guard savedState == state else { return }
        hasReadAll = true
        settle(knowing: filesListed)
    }

    private mutating func noteWhetherWhole() {
        if damaged.isEmpty, listed.allSatisfy({ !ProjectParts.isPart($0.key) || entries[$0.key] == $0.value }) { hasReadAll = true }
    }

    /// The list expects nothing here any more but what is here.
    private mutating func makeOrdinary(_ path: String) {
        listed[path] = owned.contains(path) ? entries[path] : nil
        // One that isn't in the file yet is only on this Mac, so it goes on standing in until it is saved.
        if owned.contains(path) || Self.part(path, of: project, writing) == nil { standIns[path] = nil }
    }

    /// The author doesn't want to wait any longer: what is here of every part that something is still to come for is the
    /// ordinary part again. It is so in the file with the next save, and if that fails nothing has changed. A part of
    /// which nothing is here goes on waiting.
    public mutating func keepWhatIsHere() {
        for path in awaited where isAnythingHere(path) { passedOver[path] = announced(path) }
    }

    /// The same decision, made by bringing something back from a version: for every part that is another one since.
    /// Nothing has to be decided if this Mac has read all of it.
    /// - Parameter before: the project before that.
    public mutating func keepWhatIsHere(broughtBackIn before: Project) {
        if hasReadAll { return }
        for path in awaited where isAnythingHere(path) && !canBeSetAside(path) {
            if Self.part(path, of: project, writing) != Self.part(path, of: before, writing) { passedOver[path] = announced(path) }
        }
    }

    /// Whether the author has something in place of what is announced, or has deleted what stood in for it.
    private func isAnythingHere(_ path: String) -> Bool { Self.part(path, of: project, writing) != nil || standIns[path] != nil }

    /// It is there and broken, so a new one can take its place, and nobody has to decide anything.
    private func canBeSetAside(_ path: String) -> Bool {
        standIns[path] == nil && damaged.contains(path) && entries[path].map { $0.bytes > 0 } == true
    }

    /// Goes by what the author decided about these parts. The one that was announced can come after all, also with a list
    /// of its own. What the author kept is a version by then, so it is shown like any other, and `cameAfterAll` says so.
    public mutating func passOver(_ parts: [String: String]) {
        passedOver = parts
        for (path, expected) in parts {
            if entries[path]?.fingerprint == expected {
                cameAfterAll[path] = expected
                landed[path] = expected
                if listed[path]?.fingerprint == expected { passedOver[path] = nil } else { makeOrdinary(path) }
            } else if announced(path) == expected, isAnythingHere(path) {
                makeOrdinary(path)
            } else {
                continue
            }
            notices.removeAll { $0.path == path && [.notAsListed, .stillOnItsWay].contains($0.kind) }
        }
    }

    /// Whether a later state of this file has something else in place of a part the author decided about, and what this Mac
    /// wrote there is nowhere in it. What it is doesn't matter: the one that was announced, a still newer one, or nothing.
    public func wouldBeLost(in fresh: ProjectPackage) -> Bool {
        guard fresh.access == .editable else { return false }
        return watched.contains { path in
            guard let mine = ownMark(path), !fresh.holds(mine) else { return false }
            return switch fresh.standing(path) {
            case .part(let mark): mark != mine
            case .deleted: true
            case .onItsWay: false
            }
        }
    }

    // MARK: What lands on a part the author decided about

    /// The parts on which something this Mac hasn't seen can land without asking.
    var watched: Set<String> {
        Set(passedOver.keys).union(landed.keys).filter { PartPath.historyYear(from: $0) == nil }
    }

    /// What the file has of a part.
    enum Standing: Equatable {
        case part(String)
        /// Missing or damaged. The rest of it can still arrive.
        case onItsWay
        /// Nothing in the file mentions it.
        case deleted
    }

    func standing(_ path: String) -> Standing {
        if owned.contains(path), let entry = entries[path] { return .part(entry.fingerprint) }
        return gaps.contains(path) ? .onItsWay : .deleted
    }

    /// The fingerprint of a part in the file, if it is this Mac's and not what landed there.
    public func ownMark(_ path: String) -> String? {
        entries[path].flatMap { $0.fingerprint == landed[path] ? nil : $0.fingerprint }
    }

    /// Something landed. As long as the author's decision stands, more can. After it, only the same file again: anything else
    /// is an ordinary change from another Mac.
    /// - Parameter mine: the fingerprint of what this Mac had there. Nil if it was nothing of its own.
    mutating func noteLanding(of mark: String, on path: String, wasDecided: Bool, insteadOf mine: String?) {
        landed[path] = wasDecided || landed[path] == mark ? mark : nil
        guard let mine else { return }
        cameAfterAll[path] = mark
        keptMarks[path] = mine
    }

    /// Goes by what this Mac remembers of the file: the author's decisions, and what landed since.
    public mutating func passOver(_ parts: [String: String], landed: [String: String]) {
        self.landed = landed
        passOver(parts)
    }

    /// Takes over what is known of landings from the same file, opened a moment before.
    public mutating func takeLandings(from other: ProjectPackage) {
        (landed, cameAfterAll, keptMarks) = (other.landed, other.cameAfterAll, other.keptMarks)
    }

    /// Whether what the author kept, with everything they wrote in it since, can be found among the versions, for each part
    /// that came after all. If this Mac doesn't know what it was last, that can't be said.
    public var hasKeptVersions: Bool {
        let kept = versions().versions
        return cameAfterAll.keys.allSatisfy { path in keptMarks[path].map { mark in kept.contains { $0.parts[path] == mark } } ?? false }
    }

    private mutating func noteKept(_ marks: [String: String]) { keptMarks.merge(marks) { _, new in new } }

    func fingerprint(of path: String) -> String? { entries[path]?.fingerprint }

    /// Whether one of the versions in the file has this text.
    func holds(_ mark: String) -> Bool { entries[ProjectVersion.storedCopy(mark)] != nil }

    /// Whether anything here only stands in for a part that is still to come.
    public var isWaiting: Bool { !awaited.isEmpty || notices.contains { [.stillOnItsWay, .notAsListed].contains($0.kind) } }

    /// Whether this can't be saved in place because the author wrote where something is still to come.
    public var isHeldUp: Bool {
        if awaited.isEmpty { return false }
        // As a save sees it: with what the author has decided.
        var decided = self
        decided.passOver(passedOver)
        return (try? decided.partsToLeave()) == nil
    }

    /// Says of every part that was brought back with the author's own words in it, and that something is still to come
    /// for, that it stands in. So it is the same as before the project was closed.
    /// - Parameter marks: what each was before the author wrote in it.
    package mutating func standInAsWritten(_ marks: [String: String]) {
        for path in awaited where !owned.contains(path) && standIns[path] == nil && Self.part(path, of: project, writing) != nil {
            standIns[path] = StandIn(writtenIn: marks[path] ?? "")
            notices.removeAll { $0.path == path && [.missing, .damaged].contains($0.kind) }
            notices.append(Notice(.stillOnItsWay, path))
        }
    }

    /// Whether anything here is not in the file although the author changed nothing: it stands in for a part of it.
    public var holdsPartsNotInFile: Bool {
        standIns.keys.contains { !owned.contains($0) && Self.part($0, of: project, writing) != nil }
    }

    package mutating func fillGaps(from part: (String) -> JSON?) {
        guard access == .editable else { return }
        let untouched = untouchedStandIns
        var filled: [String] = []
        for path in openGaps.sorted() {
            guard let part = part(path) else { continue }
            if let id = PartPath.section(from: path) {
                guard let section = try? ProjectSection(json: part, place: path), section.id == id else { continue }
                project.standIn(section)
            } else {
                guard takeIn(part, from: path) == .taken else { continue }
            }
            filled.append(path)
        }
        for path in filled {
            notices.removeAll { $0.path == path && [.missing, .damaged].contains($0.kind) }
            notices.append(Notice(.stillOnItsWay, path))
        }
        restamp(untouched.union(filled))
    }

    /// One part as it is in the project. Nil if there is nothing in it.
    package static func part(_ path: String, of project: Project, _ writing: WritingHistory) -> JSON? {
        if let id = PartPath.section(from: path) { return project.sections[id]?.json }
        if let year = PartPath.historyYear(from: path) { return writing.years[year]?.json }
        if path == PartPath.project { return ProjectParts.projectPart(project) }
        guard holdsAnything(in: path, of: project) else { return nil }
        return switch path {
        case PartPath.story: ProjectParts.storyPart(project)
        case PartPath.decisions: ProjectParts.decisionsPart(project)
        case PartPath.board: project.board?.json
        default: nil
        }
    }

    /// One part as it would be written down now, also if there is nothing in it. A deleted section is nothing at all.
    private func current(_ path: String) -> JSON {
        switch path {
        case PartPath.project: ProjectParts.projectPart(project)
        case PartPath.story: ProjectParts.storyPart(project)
        case PartPath.decisions: ProjectParts.decisionsPart(project)
        case PartPath.board: project.board?.json ?? .null
        default: Self.part(path, of: project, writing) ?? .null
        }
    }

    /// Whether the author has not touched what stands in for this part.
    private func isStandIn(_ path: String) -> Bool {
        standIns[path].map { $0.part != .null && $0.part == current(path) } ?? false
    }

    private var untouchedStandIns: Set<String> { Set(standIns.keys.filter(isStandIn)) }

    /// Taking in one part can change another: that one gets new identities, or a place in the order. It is not the
    /// author writing in it.
    private mutating func restamp(_ untouched: Set<String>) {
        for path in untouched { standIns[path] = StandIn(current(path)) }
    }

    /// The parts that a save in place doesn't write, because the file has or expects something there that was not read.
    /// It goes on listing them as it did. Only what is exactly the announced part may be written, for it replaces nothing.
    /// - Throws: `changedOnDisk` if the author wrote in such a part or deleted it. There are two of it then.
    private func partsToLeave() throws -> Set<String> {
        var left: Set<String> = []
        for path in gaps.union(awaited) where Self.canBeAwaited(path) {
            let announced = announced(path), here = Self.part(path, of: project, writing)
            if let announced, let here, sha256(here.data) == announced { continue }
            // Settled: the list expects nothing here any more, or nothing that this Mac hasn't read. What is here can be written.
            if here != nil, listed[path] == nil || hasReadAll { continue }
            if isStandIn(path) {
                left.insert(path)
            } else if standIns[path] != nil {
                throw PackageError.changedOnDisk
            } else if canBeSetAside(path), here != nil || PartPath.section(from: path) == nil {
                continue
            } else if here == nil {
                left.insert(path)
            } else if announced != nil {
                // Something new where another one is still to come.
                throw PackageError.changedOnDisk
            }
        }
        return left
    }

    /// Whether this is the part that the file announced, come after what stood in for it was saved.
    private func hasArrived(_ path: String, _ data: Data) -> Bool {
        guard let fingerprint = announced(path), isStandIn(path) else { return false }
        return sha256(data) == fingerprint
    }
}

/// Everything inside a package folder, by path. Links are listed but never followed.
struct Listing {
    let root: URL
    private(set) var files: [String] = []
    private(set) var folders: [String] = []
    private(set) var links: [String] = []
    private var sizes: [String: Int] = [:]
    /// The size and the moment of the last change of every file, to tell whether anything came in since.
    private(set) var marks: [String: String] = [:]

    init(_ root: URL) throws {
        self.root = root
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isFolder), isFolder.boolValue else {
            throw PackageError.notAProject
        }
        for path in try FileManager.default.subpathsOfDirectory(atPath: root.path).sorted() {
            // The Finder leaves these behind. They hold window positions, nothing of the author's.
            if path == ".DS_Store" || path.hasSuffix("/.DS_Store") { continue }
            let attributes = try FileManager.default.attributesOfItem(atPath: root.appending(path: path).path)
            if attributes[.type] as? FileAttributeType != .typeDirectory {
                let changed = (attributes[.modificationDate] as? Date)?.timeIntervalSinceReferenceDate ?? 0
                marks[path] = "\(attributes[.size] as? NSNumber ?? 0) \(changed)"
            }
            switch attributes[.type] as? FileAttributeType {
            case .typeRegular?:
                files.append(path)
                sizes[path] = (attributes[.size] as? NSNumber)?.intValue ?? 0
            case .typeDirectory?: folders.append(path)
            case .typeSymbolicLink?: links.append(path)
            default: break
            }
        }
    }

    func size(_ path: String) -> Int { sizes[path] ?? 0 }

    func data(_ path: String) throws -> Data {
        guard sizes[path] != nil else { throw CocoaError(.fileReadNoSuchFile) }
        return try Data(contentsOf: root.appending(path: path))
    }
}

// MARK: - Saving

/// The points a save passes, in order. Tests stop it at every one of them.
public enum SaveStep: Hashable, Sendable {
    case checked
    case staged
    case partlyWritten(String)
    case wrote(String)
    case sealed
    case validated
    case movedAside
    case replaced
}

public struct SaveOptions: Sendable {
    /// The author agreed to replace whatever is at the new address.
    public var replacesSomethingElse: Bool
    /// A folder of the app's own. On a drive that cannot exchange two folders in one step, a sandboxed app
    /// may not leave the old file waiting beside the new one. The finished new file then waits here until it
    /// has arrived, and `interruptedSave` finds it if the app is stopped in between.
    public var safeFolder: URL?
    /// What outside the file still needs pictures. Asked only when one is about to go. Without it, or if it throws, none goes.
    public var pictureNeeds: (@Sendable () throws -> PictureNeeds)?
    /// Whether iCloud has another state of the file that the author has not settled.
    package var isInConflict: @Sendable (URL) -> Bool = { NSFileVersion.unresolvedConflictVersionsOfItem(at: $0)?.isEmpty == false }
    /// Only tests say another time.
    public var now = Date.now
    /// Off only in tests, to act like a volume that cannot exchange two folders in one step.
    package var usesSwap = true
    /// Used only in tests, to damage the new copy before it is read back.
    package var inspectCopy: (@Sendable (URL) throws -> Void)?

    public init(
        replacesSomethingElse: Bool = false, safeFolder: URL? = nil, pictureNeeds: (@Sendable () throws -> PictureNeeds)? = nil
    ) {
        self.replacesSomethingElse = replacesSomethingElse
        self.safeFolder = safeFolder
        self.pictureNeeds = pictureNeeds
    }
}

extension ProjectPackage {
    /// Saves where the project was opened from.
    public mutating func save(options: SaveOptions = SaveOptions(), step: (SaveStep) throws -> Void = { _ in }) throws {
        guard let location else { throw PackageError.neverSaved }
        try save(to: location, options: options, step: step)
    }

    /// Writes a complete new package beside the old one, reads it back, compares, and only then
    /// exchanges the two. If anything fails before that, the old file has not been touched.
    ///
    /// Saving where the project came from needs that file as it was read. Saving anywhere else needs nothing of it:
    /// it is the way out when the file is gone or was changed, so it takes along what is still there.
    public mutating func save(
        to target: URL, options: SaveOptions = SaveOptions(), step: (SaveStep) throws -> Void = { _ in }
    ) throws {
        for _ in 0..<3 {
            do {
                return try saveOnce(to: target, options: options, step: step)
            } catch PackageError.stillArriving {
                // Whatever came in meanwhile is seen by the next try.
            }
        }
        throw PackageError.changedOnDisk
    }

    /// The file a save starts from.
    private struct Source {
        let listing: Listing
        /// Everything that was read from it is still the same.
        let isAsRead: Bool
    }

    /// Something that goes into the new package as it is.
    private struct Carried {
        let listing: Listing
        let from: String
        let to: String
    }

    private mutating func saveOnce(
        to target: URL, options: SaveOptions, step: (SaveStep) throws -> Void
    ) throws {
        let files = FileManager.default
        let isAtHome = location.map { $0.standardizedFileURL.path == target.standardizedFileURL.path } ?? false
        let isInPlace = isAtHome && !options.replacesSomethingElse
        guard access == .editable || !isInPlace && access.canBeCopied else { throw PackageError.readOnly }
        try Self.finishInterruptedMove(to: target)
        let targetExists = files.fileExists(atPath: target.path)
        if targetExists, !isAtHome, !options.replacesSomethingElse { throw PackageError.somethingElseIsThere }
        // Everything happens to a copy, so a save that fails leaves no trace here.
        var new = self
        let source = try isInPlace ? location.map { Source(listing: try checkUnchanged($0), isAsRead: true) } : findSource()
        if !isInPlace { new.entries = entries.filter { source?.listing.marks[$0.key] != nil } }
        if let source { try new.takeInArrivals(from: source, isInPlace: isInPlace) }
        if isInPlace, !new.leaving.isEmpty {
            // Taking a picture out can also write in the text. Where something is still to come, that is the reason to say
            // no, and not what another Mac wrote.
            if new.isHeldUp { throw PictureDoubt.heldUp }
            // Also in what only stands in for a part of the file, and is on the page.
            if !new.leaving.isDisjoint(with: new.project.pictures) { throw PictureDoubt.isShown }
        }
        if isInPlace {
            // Of one that came already, what it took the place of is known.
            if !passedOver.isEmpty { for kept in keptParts where cameAfterAll[kept.path] == nil { new.keptMarks[kept.path] = kept.mark } }
            new.passOver(new.passedOver)
        }
        let left = try isInPlace ? new.partsToLeave() : []
        try step(.checked)

        // 1. Decide what the new package holds.
        var carried: [Carried] = []
        var replaced: Listing?
        if targetExists, options.replacesSomethingElse, !(isAtHome && source?.isAsRead == true) {
            replaced = new.keepReplaced(target, isAtHome: isAtHome, &carried)
        }
        // What stands in for a part of the file is on the page and in the journal, and not in the file. If the file has an
        // older one there, that stays byte for byte.
        let older = left.intersection(new.owned)
        var encoded = new.parts.filter { !left.contains($0.key) }, parts = encoded.mapValues(\.data)
        for path in older {
            guard let data = try source?.listing.data(path), sha256(data) == new.entries[path]?.fingerprint else {
                throw PackageError.stillArriving
            }
            parts[path] = data
            encoded[path] = try JSON(data: data)
        }
        let project = left.isEmpty ? new.project : ProjectParts.decode(
            encoded.mapValues { .success($0) }, fallbackID: new.project.id, standIns: older
        ).project
        let away = try isInPlace || source == nil && !targetExists
            ? new.picturesToLeaveOut(source?.listing, shown: Array(parts.values), options: options) : new.picturesForCopy(source?.listing, shown: Array(parts.values), now: options.now)
        for path in away { PartPath.assetName(from: path).map { new.newAssets[$0] = nil } }
        var contents = parts
        contents.merge(new.newVersionFiles) { part, _ in part }
        for (name, data) in new.newAssets { contents[PartPath.asset(name)] = data }
        var stillDamaged: Set<String> = []
        if let source {
            for path in source.listing.files + source.listing.links {
                if away.contains(path) { continue }
                if path == PartPath.manifest {
                    // Only a copy is ever made of a project whose manifest cannot be read. The new one gets its own.
                    if access == .readOnly(.unreadableManifest) {
                        carried.append(Carried(listing: source.listing, from: path, to: new.asideName(path)))
                    }
                } else if new.damaged.contains(path) {
                    if contents[path] == nil {
                        stillDamaged.insert(path)
                        carried.append(Carried(listing: source.listing, from: path, to: path))
                    } else {
                        // The project has a new part of the same name. The unreadable one is set aside, not replaced.
                        carried.append(Carried(listing: source.listing, from: path, to: new.asideName(path)))
                    }
                } else if contents[path] == nil, !new.owned.contains(path), !ProjectParts.isPart(path) {
                    carried.append(Carried(listing: source.listing, from: path, to: path))
                }
            }
        }
        var places = Set(contents.keys)
        carried = carried.reversed().filter { places.insert($0.to).inserted }.reversed()

        // 2. Write it aside, on the same volume.
        let workspace = try files.url(
            for: .itemReplacementDirectory, in: .userDomainMask,
            appropriateFor: target.deletingLastPathComponent(), create: true
        )
        defer { try? files.removeItem(at: workspace) }
        let staging = workspace.appending(path: target.lastPathComponent, directoryHint: .isDirectory)
        try files.createDirectory(at: staging, withIntermediateDirectories: false)
        try step(.staged)

        var folders: Set<String> = Set(source?.listing.folders ?? [])
        for path in contents.keys + carried.map(\.to) {
            var folder = (path as NSString).deletingLastPathComponent
            while !folder.isEmpty {
                folders.insert(folder)
                folder = (folder as NSString).deletingLastPathComponent
            }
        }
        for folder in folders.sorted() {
            try files.createDirectory(at: staging.appending(path: folder), withIntermediateDirectories: true)
        }
        var written: [String: Manifest.Entry] = [:]
        var unread: Set<String> = []
        for item in carried {
            let from = item.listing.root.appending(path: item.from), to = staging.appending(path: item.to)
            do {
                try files.copyItem(at: from, to: to)
            } catch {
                // It cannot be read, so it cannot be copied. The very same file can still be in both packages.
                try? files.removeItem(at: to)
                if link(from.path, to.path) != 0 {
                    if isInPlace { throw error }
                    // The file this is a copy of keeps it.
                    stillDamaged.remove(item.to)
                    continue
                }
            }
            if item.listing.links.contains(item.from) { continue }
            let picture = PartPath.assetName(from: item.from)
            if picture != nil, let known = new.entries[item.from] {
                written[item.to] = known
            } else if let data = try? item.listing.data(item.from) {
                // Something else may have changed this file since it was opened. It is not ours to judge,
                // so it is carried forward as it is now.
                let entry = Manifest.Entry(bytes: data.count, fingerprint: sha256(data))
                written[item.to] = entry
                if let picture, picture.fingerprint != entry.fingerprint { stillDamaged.insert(item.to) }
            } else {
                written[item.to] = new.entries[item.from] ?? listed[item.from]
                    ?? Manifest.Entry(bytes: item.listing.size(item.from), fingerprint: "")
                unread.insert(item.to)
            }
            try step(.wrote(item.to))
        }
        for path in contents.keys.sorted() {
            guard let data = contents[path] else { continue }
            try Disk.write(data, to: staging.appending(path: path)) { try step(.partlyWritten(path)) }
            written[path] = Manifest.Entry(bytes: data.count, fingerprint: sha256(data))
            try step(.wrote(path))
        }
        let newFormat = max(format, new.least, .needed(for: new.project, in: contents.keys))
        // What was announced and not read stays announced, or nobody could tell any more that it is still to come.
        // The same goes for a version, which may show a picture that nothing else does.
        let announced = new.listed.filter { path, _ in
            left.contains(path) && (source?.listing.marks[path] != nil
                || PartPath.section(from: path).map { new.project.outline.all.contains($0) } ?? true)
                || isInPlace && path.hasPrefix(PartPath.versions) && written[path] == nil
        }
        let expected = written.merging(announced) { _, announced in announced }
        let manifest = Manifest(format: newFormat, project: project.id, files: expected, extras: new.manifestExtras)
        let manifestData = manifest.json.data
        for folder in folders { try Disk.flush(staging.appending(path: folder)) }
        try Disk.write(manifestData, to: staging.appending(path: PartPath.manifest)) {
            try step(.partlyWritten(PartPath.manifest))
        }
        if targetExists { Disk.copyAttributes(from: target, to: staging) }
        try Disk.flush(staging, completely: true)
        try step(.sealed)

        // 3. Read it back as if opening it, and compare.
        try options.inspectCopy?(staging)
        try new.validate(
            staging, project, written: written, manifest: manifestData, stillDamaged: stillDamaged, unread: unread, left: left, away: away
        )
        // The old file must still be the one this save started from.
        if isInPlace, let location { _ = try checkUnchanged(location) }
        try step(.validated)
        if let isStillWanted, !isStillWanted() { throw CancellationError() }
        // From here on the pictures are gone. If the author brought one back into the book by now, all of them stay.
        if !new.leaving.isEmpty, let isShownAgain, isShownAgain() { throw PictureDoubt.isShown }

        // 4. Exchange old and new.
        let before = self
        try Self.exchange(
            staging, of: project.id, with: target, targetExists: targetExists, options: options, step: step
        ) { old in
            // The very last moment: if someone else saved since the check above, their file goes back. The same if a
            // file came in that was not there when this save began, because it would go away with the old package.
            if isInPlace {
                if try before.checkUnchanged(old).marks != source?.listing.marks { throw PackageError.stillArriving }
            } else if let replaced, try Listing(old).marks != replaced.marks {
                throw PackageError.stillArriving
            }
        }
        new.location = target
        new.savedState = sha256(manifestData)
        new.format = newFormat
        new.access = .editable
        new.owned = Set(parts.keys)
        new.damaged = stillDamaged
        new.absent.subtract(parts.keys)
        new.notices.removeAll { [.stillOnItsWay, .notAsListed, .missing, .damaged].contains($0.kind) && parts[$0.path] != nil && !left.contains($0.path) }
        for path in parts.keys where !left.contains(path) { new.standIns[path] = nil }
        new.entries = written
        new.listed = expected
        new.settled.merge(added) { _, new in new }
        new.newAssets = [:]
        new.added = [:]
        new.newVersionFiles = [:]
        new.leaving = []
        new.picturesInUndo = nil
        new.isShownAgain = nil
        new.isStillWanted = nil
        if !isInPlace {
            // What is still on its way goes to the other file.
            new.standIns = [:]
            new.passedOver = [:]
            let missing = new.missingPictures().map(PartPath.asset)
            new.notices.removeAll { missing.contains($0.path) || [PartPath.manifest, PartPath.project].contains($0.path) }
            new.notices += missing.sorted().map { Notice(.missing, $0) }
        }
        new.noteWhetherWhole()
        self = new
        try step(.replaced)
    }

    /// Looks at the file on disk without trusting what was read earlier. Every part that was read has to be as it was.
    private func checkUnchanged(_ url: URL) throws -> Listing {
        guard FileManager.default.fileExists(atPath: url.path) else { throw PackageError.fileIsGone }
        let listing = try Listing(url)
        guard (try? listing.data(PartPath.manifest)).map(sha256) == savedState else { throw PackageError.changedOnDisk }
        for path in owned {
            let data = try? listing.data(path)
            if data.map(sha256) == entries[path]?.fingerprint { continue }
            guard let data, hasArrived(path, data) else { throw PackageError.changedOnDisk }
        }
        return listing
    }

    /// What is left of the file the project came from. Nil if nothing is.
    private func findSource() -> Source? {
        guard let location, let listing = try? Listing(location) else { return nil }
        return Source(listing: listing, isAsRead: (try? checkUnchanged(location)) != nil)
    }

    private func asideName(_ path: String) -> String {
        let mark = entries[path]?.fingerprint.prefix(12) ?? "unread"
        return "\(PartPath.setAside)\(mark)-\(path.replacingOccurrences(of: "/", with: "-"))"
    }

    // MARK: What could not be read before

    private enum TakenIn { case taken, unreadable, differs }

    /// Looks at every part that was never read, or could not be, and takes in what can be read by now.
    private mutating func takeInArrivals(from source: Source, isInPlace: Bool) throws {
        var untouched = untouchedStandIns
        defer { restamp(untouched) }
        for path in source.listing.files where ProjectParts.isPart(path) && (!owned.contains(path) || standIns[path] != nil) {
            let data = try? source.listing.data(path)
            if owned.contains(path) {
                guard let data, sha256(data) != entries[path]?.fingerprint, hasArrived(path, data) else { continue }
            } else if !source.isAsRead {
                // Somebody else's state of the project. Of that only a chapter this one is waiting for is wanted.
                guard let id = PartPath.section(from: path), project.outline.all.contains(id),
                      project.sections[id] == nil || isStandIn(path)
                else { continue }
            }
            entries[path] = data.map { Manifest.Entry(bytes: $0.count, fingerprint: sha256($0)) }
            let part = data.flatMap { try? JSON(data: $0) }
            switch part.map({ takeIn($0, from: path) }) ?? .unreadable {
            case .taken:
                owned.insert(path)
                damaged.remove(path)
                late[path] = part.map { Arrival(part: $0, standIn: standIns[path]?.part) }
                standIns[path] = nil
                notices.removeAll { $0.path == path && [.missing, .damaged, .stillOnItsWay, .notAsListed].contains($0.kind) }
                if path == PartPath.project {
                    // The older order didn't know the newer chapters. This one does.
                    let unplaced = Set(project.outline[.unplaced].map { PartPath.section($0.section) })
                    notices.removeAll { $0.kind == .notInOutline && !unplaced.contains($0.path) }
                }
                if announced(path) == nil {
                    untouched.remove(path)
                } else {
                    // Another one than was announced. It stands in from now on.
                    untouched.insert(path)
                    notices.append(Notice(.notAsListed, path))
                }
            case .unreadable:
                if owned.contains(path) { throw PackageError.changedOnDisk }
                damaged.insert(path)
            case .differs:
                // There are two of it now. In place that is for the author to settle, and a copy sets it aside.
                if isInPlace { throw PackageError.changedOnDisk }
                damaged.insert(path)
            }
        }
        for path in damaged where PartPath.assetName(from: path) != nil && newAssets.keys.allSatisfy({ PartPath.asset($0) != path }) {
            guard let data = try? source.listing.data(path) else { continue }
            entries[path] = Manifest.Entry(bytes: data.count, fingerprint: sha256(data))
            guard entries[path]?.fingerprint == PartPath.assetName(from: path)?.fingerprint else { continue }
            damaged.remove(path)
            notices.removeAll { $0.path == path && $0.kind == .damaged }
        }
    }

    /// Puts a part into the project that was not in it. What is there already always stays, unless it only stood in.
    private mutating func takeIn(_ part: JSON, from path: String) -> TakenIn {
        takeIn(part, from: path, insteadOf: standIns[path]?.part)
    }

    private mutating func takeIn(_ part: JSON, from path: String, insteadOf standIn: JSON?) -> TakenIn {
        guard let year = PartPath.historyYear(from: path) else {
            return Self.takeIn(part, from: path, insteadOf: standIn, to: &project)
        }
        guard let read = try? WritingHistory.Year(json: part, year: year, place: path) else { return .unreadable }
        writing.takeIn(read, of: year)
        return .taken
    }

    private static func takeIn(
        _ part: JSON, from path: String, insteadOf standIn: JSON?, to project: inout Project
    ) -> TakenIn {
        if let id = PartPath.section(from: path) {
            guard let section = try? ProjectSection(json: part, place: path), section.id == id else { return .unreadable }
            let here = project.sections[id]
            if here == section { return .taken }
            if let here, here.json != standIn { return .differs }
            project.takeIn(section, insteadOf: here)
            return .taken
        }
        guard [PartPath.project, PartPath.story, PartPath.decisions, PartPath.board].contains(path) else { return .unreadable }
        var parts = ProjectParts.encode(project)
        let isHeld = holdsAnything(in: path, of: project) && parts[path] != part && parts[path] != standIn
        parts[path] = part
        let (read, notices) = ProjectParts.decode(parts.mapValues { .success($0) }, fallbackID: project.id)
        if notices.contains(where: { $0.kind == .damaged }) { return .unreadable }
        if isHeld || read.id != project.id { return .differs }
        // What does not concern this part stays as it is, gaps included.
        if path == PartPath.project {
            project = read
        } else if path == PartPath.story {
            (project.items, project.storyExtras) = (read.items, read.storyExtras)
        } else if path == PartPath.board {
            project.board = read.board
        } else {
            project.kindAssignments = read.kindAssignments
            (project.decisions, project.decisionsExtras) = (read.decisions, read.decisionsExtras)
        }
        return .taken
    }

    // MARK: What was at a new place before

    /// The author chose to replace a file. If that is this same project in another state, such as the one another Mac
    /// saved, it stays within reach as a version. Nil if it is something else, which the author agreed to replace.
    private mutating func keepReplaced(_ target: URL, isAtHome: Bool, _ carried: inout [Carried]) -> Listing? {
        guard let other = try? Self.read(target), other.project.id == project.id || isAtHome, let listing = try? Listing(target)
        else { return nil }
        if other.project != project {
            var ids = IdentityMaker()
            keepVersion(of: other.project, named: "", reason: .replaced, at: .now, ids: &ids)
        }
        for (year, words) in other.writing.years { writing.takeIn(words, of: year) }
        takeRemovals(from: other)
        for path in listing.files + listing.links where path != PartPath.manifest {
            if other.damaged.contains(path) {
                carried.append(Carried(listing: listing, from: path, to: other.asideName(path)))
            } else if !ProjectParts.isPart(path) {
                carried.append(Carried(listing: listing, from: path, to: path))
            }
        }
        return listing
    }

    private func validate(
        _ staging: URL, _ project: Project, written: [String: Manifest.Entry], manifest: Data, stillDamaged: Set<String>,
        unread: Set<String>, left: Set<String>, away: Set<String>
    ) throws {
        let copy = try Self.read(staging)
        var problems = copy.notices.compactMap { notice -> String? in
            switch notice.kind {
            case .changedOutside: notice.description
            case .notAsListed where !left.contains(notice.path): notice.description
            case .damaged where !stillDamaged.contains(notice.path) && !unread.contains(notice.path): notice.description
            default: nil
            }
        }
        if copy.savedState != sha256(manifest) { problems.append("the manifest reads differently") }
        if copy.access != .editable { problems.append("the copy cannot be edited") }
        if copy.project != project { problems.append("the project reads differently") }
        if copy.writing != writing { problems.append("the writing history reads differently") }
        for (path, entry) in written where copy.entries[path] != entry && !unread.contains(path) { problems.append("\(path) reads differently") }
        for name in copy.project.pictures where away.contains(PartPath.asset(name)) { problems.append("\(name) is needed") }
        for name in newAssets.keys {
            let data = try Data(contentsOf: staging.appending(path: PartPath.asset(name)))
            if sha256(data) != name.fingerprint { problems.append("\(name) reads differently") }
        }
        if !problems.isEmpty { throw PackageError.didNotReadBack(problems) }
    }

    private static func exchange(
        _ staging: URL, of project: ProjectID, with target: URL, targetExists: Bool, options: SaveOptions,
        step: (SaveStep) throws -> Void, checkOld: (URL) throws -> Void
    ) throws {
        let folder = target.deletingLastPathComponent()
        guard targetExists else {
            try Disk.move(staging, to: target)
            try Disk.settle(target)
            return
        }
        if options.usesSwap, try Disk.swap(staging, target) {
            do {
                try checkOld(staging)
            } catch {
                _ = try Disk.swap(staging, target)
                throw error
            }
            // The old file is now in the temporary folder and goes away with it.
            try Disk.settle(target)
            return
        }
        // Without an exchange there is a moment with no file at the address. The old one waits beside it
        // under a hidden name, and opening or saving puts it back if the save never finished.
        let previous = folder.appending(path: "\(previousPrefix(for: target))\(UUID().uuidString)")
        do {
            try Disk.move(target, to: previous)
        } catch let error as CocoaError where error.isRefusal {
            guard let safeFolder = options.safeFolder else { throw error }
            return try exchange(
                staging, with: target, keeping: safeCopy(of: project, in: safeFolder), step: step, checkOld: checkOld
            )
        }
        do {
            try Disk.settle(previous)
            try step(.movedAside)
            try checkOld(previous)
            try Disk.move(staging, to: target)
        } catch {
            try Disk.move(previous, to: target)
            throw error
        }
        try Disk.settle(target)
        try? FileManager.default.removeItem(at: previous)
    }

    /// The way for a sandboxed app on such a drive. At every moment there is a complete file: the old one at
    /// the address, or the new one in the app's own folder, or the new one at the address.
    private static func exchange(
        _ staging: URL, with target: URL, keeping copy: URL, step: (SaveStep) throws -> Void,
        checkOld: (URL) throws -> Void
    ) throws {
        let files = FileManager.default
        // A name of its own for every save, because another file of the same project can be on its way as well.
        let copy = copy.deletingLastPathComponent().appending(path: "\(copy.lastPathComponent)-\(UUID().uuidString)", directoryHint: .isDirectory)
        let partial = copy.appendingPathExtension("partial")
        try files.createDirectory(at: partial, withIntermediateDirectories: true)
        // As long as this save runs nobody takes the copy for a leftover, in this app or in another copy of it.
        let lock = Disk.lock(partial)
        defer {
            for leftover in [partial, copy] { try? files.removeItem(at: leftover) }
            if let lock { close(lock) }
        }
        for name in try files.contentsOfDirectory(atPath: staging.path) {
            try files.copyItem(at: staging.appending(path: name), to: partial.appending(path: name))
        }
        let listing = try Listing(partial)
        for path in listing.files + listing.folders { try Disk.flush(partial.appending(path: path)) }
        // Only a finished copy ever has the name that is looked for.
        try Disk.move(partial, to: copy)
        try Disk.settle(copy)

        let previous = staging.deletingLastPathComponent().appending(path: "previous", directoryHint: .isDirectory)
        try Disk.move(target, to: previous)
        do {
            try step(.movedAside)
            try checkOld(previous)
            try Disk.move(staging, to: target)
        } catch {
            try Disk.move(previous, to: target)
            throw error
        }
        try Disk.settle(target)
    }

    private static func safeCopy(of project: ProjectID, in folder: URL) -> URL {
        folder.appending(path: "\(project)", directoryHint: .isDirectory)
    }

    /// The finished file of a save that was stopped before it arrived, the newest if there are several. Only of interest
    /// when there is no file at the project's own address; otherwise that one is complete, and `forgetInterruptedSave`
    /// tidies up.
    public static func interruptedSave(of project: ProjectID, in safeFolder: URL) -> URL? {
        leftovers(of: project, in: safeFolder)
            .filter { $0.pathExtension != "partial" && !Disk.isLocked($0) && (try? read($0))?.access == .editable }
            .max { modified($0) < modified($1) }
    }

    /// Those of saves that are still running stay.
    public static func forgetInterruptedSave(of project: ProjectID, in safeFolder: URL) {
        for copy in leftovers(of: project, in: safeFolder) where !Disk.isLocked(copy) { try? FileManager.default.removeItem(at: copy) }
    }

    /// Earlier builds gave them no more than the project's own name.
    private static func leftovers(of project: ProjectID, in safeFolder: URL) -> [URL] {
        let first = safeCopy(of: project, in: safeFolder).lastPathComponent
        return ((try? FileManager.default.contentsOfDirectory(atPath: safeFolder.path)) ?? [])
            .filter { $0.hasPrefix(first) }.map { safeFolder.appending(path: $0, directoryHint: .isDirectory) }
    }

    private static func previousPrefix(for target: URL) -> String { ".\(target.lastPathComponent).previous-" }

    /// Puts the old file back if a save was stopped between taking it away and bringing in the new one.
    private static func finishInterruptedMove(to target: URL) throws {
        let files = FileManager.default
        let folder = target.deletingLastPathComponent()
        let prefix = previousPrefix(for: target)
        // A sandboxed app may not be allowed to look here. Then it also never left anything here.
        let names = ((try? files.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasPrefix(prefix) }
        guard !names.isEmpty else { return }
        if !files.fileExists(atPath: target.path) {
            let newest = names.map { folder.appending(path: $0) }
                .filter { (try? read($0).access) != nil }
                .max { modified($0) < modified($1) }
            if let newest { try Disk.move(newest, to: target) }
            return
        }
        // The new file is in place and complete, so the older state of the same project is no longer needed.
        // Any other project that waits here is somebody's work and stays.
        // One with gaps may lack exactly what the older state still has.
        guard let current = try? read(target), current.access == .editable,
              !current.notices.contains(where: { $0.kind == .missing || $0.kind == .damaged })
        else { return }
        for name in names {
            let waiting = folder.appending(path: name)
            if (try? read(waiting).project.id) == current.project.id { try? files.removeItem(at: waiting) }
        }
    }

    private static func modified(_ url: URL) -> Date {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return attributes?[.modificationDate] as? Date ?? .distantPast
    }
}

// MARK: - Pictures

extension ProjectPackage {
    /// Adds a picture's file, exactly as it is. The same picture added twice is stored once.
    public mutating func addPicture(_ data: Data, fileExtension: String) throws -> AssetName {
        guard let name = AssetName(data: data, fileExtension: fileExtension) else { throw PackageError.noSuchPicture }
        keep(data, as: name)
        return name
    }

    /// Kept also if the file has it. A save that is under way may be taking it out just now.
    private mutating func keep(_ data: Data, as name: AssetName) {
        added[name] = UUID()
        if newAssets[name] != nil { return }
        let path = PartPath.asset(name)
        if let current = try? picture(name) {
            let mark = sha256(current)
            if mark != name.fingerprint {
                // The file under this name is damaged. The good one takes its place and it is set aside.
                entries[path] = Manifest.Entry(bytes: current.count, fingerprint: mark)
                damaged.insert(path)
            }
        }
        newAssets[name] = data
    }

    public func picture(_ name: AssetName) throws -> Data {
        if let data = newAssets[name] { return data }
        if isRemoved(name) { throw PackageError.pictureWasRemoved }
        guard let location, entries[PartPath.asset(name)] != nil else { throw PackageError.noSuchPicture }
        return try Data(contentsOf: location.appending(path: PartPath.asset(name)))
    }

    /// Pictures the text shows whose files are not there, and nobody knows why. One that was removed is not missing.
    public func missingPictures() -> Set<AssetName> {
        project.pictures.filter { !hasPicture($0) && !isRemoved($0) }
    }

    /// Whether the file of a picture is here, saved or not.
    public func hasPicture(_ name: AssetName) -> Bool { newAssets[name] != nil || entries[PartPath.asset(name)] != nil }

    /// Reads every picture file and compares it with its name. Slower, so not part of opening.
    public func checkPictures() -> [Notice] {
        guard let location else { return [] }
        return entries.keys.sorted().compactMap { path in
            guard let name = PartPath.assetName(from: path) else { return nil }
            guard let data = try? Data(contentsOf: location.appending(path: path)) else {
                return Notice(.missing, path)
            }
            return sha256(data) == name.fingerprint ? nil : Notice(.damaged, path)
        }
    }

    package var unsavedPictures: [AssetName: Data] { newAssets }

    package mutating func restoreUnsavedPictures(_ pictures: [AssetName: Data]) {
        for (name, data) in pictures { keep(data, as: name) }
    }
}

extension Project {
    /// The file of every picture the book shows, in the text and on the pinboard, where a PDF counts as one.
    public var pictures: Set<AssetName> {
        WholeBook.onRead?()
        return sections.values.reduce(into: board?.assets ?? []) { $0.formUnion($1.assets) }
    }
}

// MARK: - Versions

/// The whole project as it was at one moment, kept inside the package under a name.
public struct ProjectVersion: Hashable, Sendable, Identifiable {
    public struct Reason: OpenName {
        public let name: ExactString
        public init(name: ExactString) { self.name = name }

        public static let author: Reason = "author"
        public static let beforeChange: Reason = "before-change"
        public static let beforeRestore: Reason = "before-restore"
        /// Another state of the project that something else was put in the place of.
        public static let replaced: Reason = "replaced"
    }

    public let id: VersionID
    public let name: ExactString
    public let reason: Reason
    public let created: Date
    /// Each part of the project and the fingerprint of its stored copy. Chapters that did not
    /// change between versions share one copy.
    package let parts: [String: String]
    package let extras: JSONObject

    fileprivate init(
        id: VersionID, name: ExactString, reason: Reason, created: Date, parts: [String: String]
    ) {
        self.id = id
        self.name = name
        self.reason = reason
        self.created = created
        self.parts = parts
        extras = JSONObject()
    }

    static func storedCopy(_ fingerprint: String) -> String {
        "\(PartPath.versionParts)\(fingerprint).json"
    }
}

extension ProjectVersion: Storable {
    public init(json: JSON, place: String) throws {
        var fields = try FieldReader(json, place: place)
        id = try fields.requiredIdentity("id")
        name = try fields.text("name") ?? ""
        reason = try fields.name("reason") ?? .author
        let date = try fields.requiredText("created").string
        guard let created = try? Date(date, strategy: .iso8601) else {
            throw FormatError(place: "\(place).created", reason: "is not a date")
        }
        self.created = created
        var parts: [String: String] = [:]
        for value in try fields.values("parts") {
            var part = try FieldReader(value, place: "\(place).parts")
            parts[try part.requiredText("path").string] = try part.requiredText("sha256").string
        }
        self.parts = parts
        extras = fields.rest
    }

    public var json: JSON {
        var fields = FieldWriter()
        fields.set("id", id)
        fields.set("name", text: name)
        fields.set("reason", name: reason)
        fields.set("created", .string(ExactString(created.formatted(.iso8601))))
        fields.set("parts", .array(parts.keys.sorted().map { path in
            var part = FieldWriter()
            part.set("path", .string(ExactString(path)))
            part.set("sha256", .string(ExactString(parts[path] ?? "")))
            return part.finish(JSONObject())
        }))
        return fields.finish(extras)
    }
}

extension ProjectPackage {
    /// Keeps the project as it is now. It reaches the disk with the next save.
    @discardableResult
    public mutating func keepVersion(
        named name: ExactString, reason: ProjectVersion.Reason = .author, at date: Date, ids: inout IdentityMaker
    ) -> ProjectVersion {
        keepVersion(of: project, named: name, reason: reason, at: date, ids: &ids)
    }

    /// Keeps what is open as a version of its file as it is now, before the author goes back to that file.
    public mutating func keepVersion(ofOpen open: ProjectPackage, named name: ExactString, at date: Date, ids: inout IdentityMaker) {
        restoreUnsavedPictures(open.unsavedPictures)
        // What was removed there says so in that version.
        takeRemovals(from: open)
        // Going back takes away words, not the days on which they were written.
        for (year, words) in open.writing.years { writing.takeIn(words, of: year) }
        keepVersion(of: open.project, named: name, reason: .replaced, at: date, ids: &ids)
    }

    /// Keeps another state of the project, one that is not the one here.
    /// - Parameter replaced: parts that were something else in it, as they were written.
    @discardableResult
    public mutating func keepVersion(
        of project: Project, with replaced: [String: Data] = [:], named name: ExactString, reason: ProjectVersion.Reason, at date: Date, ids: inout IdentityMaker
    ) -> ProjectVersion {
        var parts: [String: String] = [:]
        let parted = ProjectParts.encode(project).mapValues(\.data).merging(replaced, uniquingKeysWith: { $1 })
        least = max(least, .needed(for: project, in: parted.keys))
        for (path, data) in parted {
            let mark = sha256(data)
            parts[path] = mark
            let copy = ProjectVersion.storedCopy(mark)
            if entries[copy]?.fingerprint != mark { newVersionFiles[copy] = data }
        }
        let whole = Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
        let version = ProjectVersion(id: ids.make(), name: name, reason: reason, created: whole, parts: parts)
        newVersionFiles[PartPath.version(version.id)] = version.json.data
        return version
    }

    func stored(_ path: String) throws -> Data {
        if let data = newVersionFiles[path] { return data }
        guard let location, entries[path] != nil else { throw PackageError.noSuchVersion }
        return try Data(contentsOf: location.appending(path: path))
    }

    /// Every version, oldest first. One that cannot be read is reported, never removed.
    public func versions() -> (versions: [ProjectVersion], notices: [Notice]) {
        var versions: [ProjectVersion] = [], notices: [Notice] = []
        let paths = Set(entries.keys).union(newVersionFiles.keys).filter {
            $0.hasPrefix(PartPath.versions) && !$0.hasPrefix(PartPath.versionParts) && $0.hasSuffix(".json")
        }
        for path in paths.sorted() {
            do {
                versions.append(try ProjectVersion(json: JSON(data: try stored(path)), place: path))
            } catch {
                notices.append(Notice(.damaged, path, detail: String(describing: error)))
            }
        }
        versions.sort { ($0.created, $0.id.description) < ($1.created, $1.id.description) }
        return (versions, notices)
    }

    /// The project as a version kept it. Parts of it that cannot be read are reported.
    public func project(in version: ProjectVersion) -> (project: Project, notices: [Notice]) {
        let parts = version.parts.mapValues { mark in
            Result<JSON, any Error> {
                let data = try stored(ProjectVersion.storedCopy(mark))
                guard sha256(data) == mark else {
                    throw FormatError(place: "version", reason: "a stored part was changed")
                }
                return try JSON(data: data)
            }
        }
        return ProjectParts.decode(parts, fallbackID: project.id)
    }

    /// Makes a change that touches much of the project, such as a rename.
    /// A named version is saved first. If that fails, the change does not happen.
    @discardableResult
    public mutating func makeLargeChange(
        named name: ExactString, reason: ProjectVersion.Reason = .beforeChange, at date: Date,
        ids: inout IdentityMaker, _ change: (inout Project, inout IdentityMaker) throws -> Void
    ) throws -> ProjectVersion {
        var copy = self
        let version = copy.keepVersion(named: name, reason: reason, at: date, ids: &ids)
        try copy.save()
        self = copy
        var changed = project
        try change(&changed, &ids)
        project = changed
        return version
    }

    /// Goes back to a version, after keeping the project as it is now.
    @discardableResult
    public mutating func restore(
        _ version: ProjectVersion, named name: ExactString, at date: Date, ids: inout IdentityMaker
    ) throws -> [Notice] {
        let (old, notices) = project(in: version)
        try makeLargeChange(named: name, reason: .beforeRestore, at: date, ids: &ids) { project, _ in
            project.goBack(to: old, asIn: version)
        }
        return notices
    }
}
