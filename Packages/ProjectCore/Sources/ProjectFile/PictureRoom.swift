import Foundation
import ProjectModel

// Pictures leave a file here and nowhere else. `SaveOptions` and `removePictures` only say what is wanted; whether a
// picture may go is decided in `picturesToLeaveOut`, while the new file is put together. See docs/FORMAT.md.

/// Why no picture is taken out of the file now. Nothing was changed.
public enum PictureDoubt: Error, Hashable, Sendable {
    /// The file can't be saved, because the author wrote in a part that something is still to come for.
    case heldUp
    /// Something in the file can't be read, so nobody knows which pictures it uses.
    case unreadable
    /// iCloud has two states of the file, and the author has not chosen one.
    case inConflict
    /// A newer version wrote the file and may use pictures in a way this one does not know.
    case newerFormat
    /// The book shows the picture.
    case isShown
    /// Unsaved writing that waits on this Mac needs it.
    case isWaitedFor
    /// Nobody said what else on this Mac needs pictures.
    case notAsked
}

/// A picture in the file that the book does not show.
public struct SparePicture: Hashable, Sendable, Identifiable {
    public let name: AssetName
    public let bytes: Int
    /// The versions that show it, newest first. Empty if it only waits to go by itself.
    public let versions: [ProjectVersion]
    /// The days until it goes by itself, if no version shows it. 0 if the next save takes it. Nil if Undo may still need it.
    public let daysLeft: Int?
    /// Something damaged may have shown it, so it doesn't go by itself.
    public var mayBeInDamaged = false
    /// Another part of the project may still arrive and show it, so it doesn't go by itself.
    public var mayBeInLatePart = false

    public var id: AssetName { name }
}

/// What needs pictures without being in the file. A picture goes by its fingerprint, whatever type its name says.
public struct PictureNeeds: Sendable {
    /// Of unsaved writing that is not open here.
    public var waiting: Set<String>
    /// Of this project's own journal and its undo steps. The author can still choose to remove these.
    public var own: Set<String>
    /// Something damaged was set aside on this Mac. It may have named any picture, so none goes by itself.
    public var isUncertain = false

    public init(waiting: Set<String> = [], own: Set<String> = []) {
        self.waiting = waiting
        self.own = own
    }
}

/// Finds the pictures that a file mentions. It looks at the bytes, not at the meaning, so a mention in something this
/// version does not understand counts as well.
public enum PictureMentions {
    public static func find(in data: Data) -> Set<String> {
        var found: Set<String> = []
        data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            var length = 0
            for index in 0...bytes.count {
                if index < bytes.count {
                    let byte = bytes[index]
                    if byte >= 0x30 && byte <= 0x39 || byte >= 0x61 && byte <= 0x66 {
                        length += 1
                        continue
                    }
                }
                if length == 64 { found.insert(String(decoding: bytes[(index - 64)..<index], as: UTF8.self)) }
                length = 0
            }
        }
        return found
    }
}

/// What the manifest says about pictures that left the file or are about to.
struct PictureRecords {
    private static let removedKey: ExactString = "removedPictures", unusedKey: ExactString = "unusedPictures"

    struct Unused: Equatable {
        /// Since when nothing uses it. Moved forward by time that doesn't count.
        var since: Date
        /// When a save last found that so.
        var seen: Date
        var extras = JSONObject()
    }

    struct Removed: Equatable {
        var date: Date
        var extras = JSONObject()
    }

    var removed: [AssetName: Removed] = [:]
    var unused: [AssetName: Unused] = [:]
    /// Entries that can't be read. They are kept.
    private var others: [ExactString: [JSON]] = [:]

    init(_ manifest: JSONObject) {
        func read(_ key: ExactString, _ take: (AssetName, inout FieldReader) throws -> Void) {
            guard let list = manifest[key] else { return }
            guard case .array(let entries) = list else { return others[key] = [list] }
            for entry in entries {
                do {
                    var fields = try FieldReader(entry, place: "manifest.\(key)")
                    guard let name = AssetName(try fields.requiredText("asset").string) else {
                        throw FormatError(place: "manifest.\(key).asset", reason: "is not the name of a picture")
                    }
                    try take(name, &fields)
                } catch {
                    others[key, default: []].append(entry)
                }
            }
        }
        var removed: [AssetName: Removed] = [:], unused: [AssetName: Unused] = [:]
        read(Self.removedKey) { name, fields in
            let date = try Self.date("removed", &fields)
            removed[name] = Removed(date: date, extras: fields.rest)
        }
        read(Self.unusedKey) { name, fields in
            let since = try Self.date("since", &fields), seen = try Self.date("seen", &fields)
            unused[name] = Unused(since: since, seen: seen, extras: fields.rest)
        }
        self.removed = removed
        self.unused = unused
    }

    private static func date(_ key: ExactString, _ fields: inout FieldReader) throws -> Date {
        try Date(fields.requiredText(key).string, strategy: .iso8601)
    }

    /// The manifest's own fields with these in them. A list without entries is left out.
    func written(in manifest: JSONObject) -> JSONObject {
        func entry(_ name: AssetName, _ dates: [(ExactString, Date)], _ extras: JSONObject) -> JSON {
            var fields = FieldWriter()
            fields.set("asset", .string(ExactString("\(name)")))
            for (key, date) in dates { fields.set(key, .string(ExactString(date.formatted(.iso8601)))) }
            return fields.finish(extras)
        }
        func inOrder<Entry>(_ entries: [AssetName: Entry]) -> [(key: AssetName, value: Entry)] {
            entries.sorted { $0.key.description < $1.key.description }
        }
        let lists: [(ExactString, [JSON])] = [
            (Self.removedKey, inOrder(removed).map { entry($0.key, [("removed", $0.value.date)], $0.value.extras) }),
            (Self.unusedKey, inOrder(unused).map { entry($0.key, [("since", $0.value.since), ("seen", $0.value.seen)], $0.value.extras) }),
        ]
        var manifest = manifest
        for (key, entries) in lists {
            let all = entries + (others[key] ?? [])
            manifest[key] = all.isEmpty ? nil : .array(all)
        }
        return manifest
    }

    /// What else the manifest says that this version does not know.
    static func rest(of manifest: JSONObject) -> JSONObject {
        var rest = manifest
        rest[removedKey] = nil
        rest[unusedKey] = nil
        return rest
    }

    // MARK: Time

    static let day: TimeInterval = 24 * 60 * 60
    /// How long nothing may use a picture before it goes by itself. Another Mac can't be asked, so it gets this long to
    /// say that it still does.
    static let patience: TimeInterval = 30 * day
    /// The most that counts between two saves. A clock that jumps ahead can bring a picture no closer to its end than this.
    static let longestStep: TimeInterval = 7 * day

    /// How many days a picture still stays if nothing uses it. Asks `noteUnused`, so that both always agree.
    func daysLeft(_ name: AssetName, now: Date) -> Int {
        var records = self
        if records.noteUnused(name, now: now) { return 0 }
        guard let since = records.unused[name]?.since else { return 0 }
        return max(1, Int(((Self.patience - now.timeIntervalSince(since)) / Self.day).rounded(.up)))
    }

    /// Notes that nothing uses a picture now.
    /// - Returns: whether that has been so for long enough.
    mutating func noteUnused(_ name: AssetName, now: Date) -> Bool {
        let now = Date(timeIntervalSince1970: now.timeIntervalSince1970.rounded(.down))
        // The clock went back, further than when a Mac puts its own right. Then nobody knows how long it has been.
        guard var entry = unused[name], entry.since <= entry.seen, entry.seen <= now + 60 * 60 else {
            unused[name] = Unused(since: now, seen: now)
            return false
        }
        let step = now.timeIntervalSince(entry.seen)
        // Once a day is enough, so that saving again writes the same file.
        if step >= Self.day {
            entry.since += max(0, step - Self.longestStep)
            entry.seen = now
            unused[name] = entry
        }
        return now.timeIntervalSince(entry.since) >= Self.patience
    }
}

/// Everything in a file that uses pictures, except the book as it is now.
private struct PictureUses {
    /// By fingerprint, newest first.
    var versions: [String: [ProjectVersion]] = [:]
    var elsewhere: Set<String> = []
    /// Something in the file was set aside damaged, and what it showed can't be read any more. The author can still choose
    /// to remove a picture, and none goes by itself.
    var isUncertain = false
    /// Something may still come, and nobody here has read which pictures it shows. The same goes for it.
    var isLatePossible = false

    /// Whether what is found here is all there is.
    var isAll: Bool { !isUncertain && !isLatePossible }
}

extension ProjectPackage {
    var pictureRecords: PictureRecords { PictureRecords(manifestExtras) }

    /// Whether a picture was taken out of the file for good. One that was added again is not.
    public func isRemoved(_ name: AssetName) -> Bool {
        !hasPicture(name) && (removedPictures.contains(name) || removedElsewhere.contains(name))
    }

    /// The places of these pictures are about to be pasted, from a book that removed them for good. This one then knows it
    /// too. Not if it has the picture itself, and not if it lost the picture: a loss never looks like a decision.
    public mutating func noteRemovedElsewhere(_ names: Set<AssetName>) {
        // Every change comes through here, and looking for pictures reads the whole book.
        if names.isEmpty { return }
        let shown = project.pictures
        removedElsewhere.formUnion(names.filter {
            !hasPicture($0) && !removedPictures.contains($0) && !shown.contains($0) && listed[PartPath.asset($0)] == nil
        })
    }

    /// Writes down what was removed elsewhere if a place of it is in this file, and nothing if there is none, such as after
    /// an undo. Without being certain it is written down.
    private mutating func noteRemovedElsewhere(in records: inout PictureRecords, _ listing: Listing?, _ inBook: Set<String>, now: Date) {
        removedElsewhere = removedElsewhere.filter { !hasPicture($0) }
        let gone = removedElsewhere.filter { !inBook.contains($0.fingerprint) }
        // Most of the time they are all in the book, and nothing has to be read.
        let found = gone.isEmpty ? nil : try? pictureUses(listing), uses = found?.isAll == true ? found : nil
        for name in removedElsewhere {
            let mark = name.fingerprint
            let isUsed = !gone.contains(name) || uses.map { $0.versions[mark] != nil || $0.elsewhere.contains(mark) } ?? true
            if !isUsed {
                records.removed[name] = nil
            } else if records.removed[name] == nil {
                records.removed[name] = PictureRecords.Removed(date: Date(timeIntervalSince1970: now.timeIntervalSince1970.rounded(.down)))
            }
        }
    }

    /// Takes over what another state of this project says was removed, for writing that goes on without its file.
    package mutating func takeRemovals(from other: ProjectPackage) {
        var records = pictureRecords
        records.removed.merge(other.pictureRecords.removed) { mine, _ in mine }
        manifestExtras = records.written(in: manifestExtras)
        removedElsewhere.formUnion(other.removedElsewhere)
    }

    /// Marks pictures the author chose to remove from every version. They go with the next save in place, or that save
    /// throws a `PictureDoubt` and nothing changes.
    public mutating func removePictures(_ names: Set<AssetName>) { leaving.formUnion(names) }

    /// The pictures in the file that the book does not show, largest first.
    public func sparePictures(needs: PictureNeeds, now: Date = .now) throws -> [SparePicture] {
        guard let location else { return [] }
        let listing = try Listing(location)
        let candidates = pictures(in: listing)
        if candidates.isEmpty { return [] }
        let shown = Self.mentions(in: parts.values.map(\.data)), uses = try pictureUses(listing), records = pictureRecords
        return candidates.compactMap { path, name in
            let mark = name.fingerprint
            if shown.contains(mark) || uses.elsewhere.contains(mark) || needs.waiting.contains(mark) { return nil }
            let versions = uses.versions[mark] ?? []
            let isUncertain = uses.isUncertain || needs.isUncertain
            let isWaiting = versions.isEmpty && !needs.own.contains(mark) && !isUncertain && !uses.isLatePossible
            return SparePicture(
                name: name, bytes: listing.size(path), versions: versions, daysLeft: isWaiting ? records.daysLeft(name, now: now) : nil,
                mayBeInDamaged: isUncertain, mayBeInLatePart: uses.isLatePossible
            )
        }.sorted { ($1.bytes, $0.name.description) < ($0.bytes, $1.name.description) }
    }

    /// The versions that show a picture, newest first, and whether a part that may still arrive could show it as well.
    public func versions(showing name: AssetName) throws -> (versions: [ProjectVersion], mayBeInLatePart: Bool) {
        guard let location else { return ([], false) }
        let uses = try pictureUses(Listing(location))
        return (uses.versions[name.fingerprint] ?? [], uses.isLatePossible)
    }

    /// Pictures this Mac took out of the file for good, as it still knows. A state of the file from before that can come
    /// with a part that was late. Where that state doesn't bring the picture itself, it is removed and not lost.
    public mutating func takeRemovals(_ names: Set<AssetName>) {
        let gone = names.filter { !hasPicture($0) }
        // What the file says itself stays as it is.
        removedElsewhere.formUnion(gone.subtracting(removedPictures))
        notices.removeAll { notice in notice.kind == .missing && gone.contains { PartPath.asset($0) == notice.path } }
    }

    /// What `takeRemovals` has to be told if something still comes, or if the file doesn't say it yet.
    public var removalsToRemember: Set<AssetName> {
        awaited.isEmpty && passedOver.isEmpty ? removedElsewhere : removedElsewhere.union(removedPictures)
    }

    private func pictures(in listing: Listing) -> [(path: String, name: AssetName)] {
        listing.files.compactMap { path in PartPath.assetName(from: path).map { (path, $0) } }
    }

    private static func mentions(in files: [Data]) -> Set<String> {
        files.reduce(into: []) { $0.formUnion(PictureMentions.find(in: $1)) }
    }

    /// Reads all of the file. Throws while anything is still to come for it, or can't be read, because that could use any
    /// picture. Whether something is still to come is asked where a save asks it (`awaited`, `isToCome`).
    /// - Parameter listing: nil if there is no file yet. Then the versions that wait for the first save are looked at.
    private func pictureUses(_ listing: Listing?) throws -> PictureUses {
        if format > .current { throw PictureDoubt.newerFormat }
        let there = Set(listing?.files ?? [])
        // One that is there and has something in it is broken. An empty one is only a place for what is to come.
        if damaged.contains(where: { PartPath.assetName(from: $0) == nil && there.contains($0) && listing?.size($0) != 0 }) {
            throw PictureDoubt.unreadable
        }
        var uses = PictureUses(), read: Set<String> = [PartPath.manifest]
        uses.isLatePossible = !awaited.isEmpty || !standIns.isEmpty || !listed.keys.allSatisfy(there.contains)
            // The author stopped waiting for these, but they can still come.
            || !passedOver.isEmpty
            // The order names a chapter that the list doesn't.
            || !openGaps.subtracting(absent).isEmpty
        /// A file that is no part, as it is now.
        func data(_ path: String) throws -> Data {
            guard let data = try? listing?.data(path) else { throw PictureDoubt.unreadable }
            if isToCome(path, there: Manifest.Entry(bytes: data.count, fingerprint: sha256(data))) { uses.isLatePossible = true }
            return data
        }

        func isVersion(_ path: String) -> Bool { path.hasPrefix(PartPath.versions) && !path.hasPrefix(PartPath.versionParts) }
        var arrived: Set<String> = []
        for path in there where isVersion(path) { if sha256(try data(path)) == listed[path]?.fingerprint { arrived.insert(path) } }
        let isVersionLate = listed.keys.contains { isVersion($0) && !arrived.contains($0) }
        let (versions, notices) = versions()
        if !notices.isEmpty { throw PictureDoubt.unreadable }
        var known: [String: Set<String>] = [:]
        for version in versions.reversed() {
            var shown = PictureMentions.find(in: version.json.data).subtracting(version.parts.values)
            for mark in version.parts.values {
                let path = ProjectVersion.storedCopy(mark)
                if known[path] == nil {
                    // It isn't here yet, and the list knows of it. That is a reason to be careful, and not damage.
                    if !there.contains(path), listed[path] != nil { continue }
                    guard let data = try? stored(path), sha256(data) == mark else { throw PictureDoubt.unreadable }
                    known[path] = PictureMentions.find(in: data)
                }
                shown.formUnion(known[path] ?? [])
            }
            for mark in shown { uses.versions[mark, default: []].append(version) }
            read.insert(PartPath.version(version.id))
        }
        read.formUnion(known.keys)
        // Whatever else is in there, such as files of a newer version or damaged ones that were set aside.
        for path in listing?.files ?? [] where !read.contains(path) && !ProjectParts.isPart(path) && PartPath.assetName(from: path) == nil {
            let data = try data(path)
            // Belongs to a version that is still to come, so it is late like that one.
            if isVersionLate, path.hasPrefix(PartPath.versionParts) { continue }
            uses.elsewhere.formUnion(PictureMentions.find(in: data))
            if path.hasPrefix(PartPath.setAside), !Self.saysAllItSaid(data, path) { uses.isUncertain = true }
        }
        uses.elsewhere.formUnion(PictureMentions.find(in: JSON.object(PictureRecords.rest(of: manifestExtras)).data))
        return uses
    }

    /// Whether what was set aside is still whole, so that every picture it showed can be found in it.
    private static func saysAllItSaid(_ data: Data, _ path: String) -> Bool {
        // The name says what it was, after the start of its fingerprint.
        let was = path.dropFirst(PartPath.setAside.count).drop { $0 != "-" }.dropFirst()
        // A picture shows no other.
        if was.hasPrefix(PartPath.assets.replacing("/", with: "-")) { return true }
        guard let json = try? JSON(data: data) else { return false }
        return !was.hasPrefix(PartPath.sections.replacing("/", with: "-")) || (try? ProjectSection(json: json, place: path)) != nil
    }

    /// A copy somewhere else keeps every picture, and nothing is known yet about how long it does without one.
    mutating func picturesForCopy(_ listing: Listing?, shown: [Data], now: Date) throws -> Set<String> {
        if !leaving.isEmpty { throw PictureDoubt.notAsked }
        var records = pictureRecords
        records.unused = [:]
        records.removed = records.removed.filter { name, _ in !hasPicture(name) }
        noteRemovedElsewhere(in: &records, listing, Self.mentions(in: shown), now: now)
        manifestExtras = records.written(in: manifestExtras)
        return []
    }

    /// The one place that decides which pictures a save leaves out, and writes down why.
    ///
    /// - What the author chose goes now, or the save is refused.
    /// - What nothing uses goes once that has been so for `PictureRecords.patience`. Any doubt starts the count again.
    /// - What the book shows never goes.
    /// - Parameters:
    ///   - listing: the file this save starts from. Nil if there is none yet.
    ///   - shown: every part of the book as this save writes it.
    /// - Returns: the paths of the pictures.
    mutating func picturesToLeaveOut(_ listing: Listing?, shown: [Data], options: SaveOptions) throws -> Set<String> {
        var records = pictureRecords
        defer { manifestExtras = records.written(in: manifestExtras) }
        // Also what comes into the file with this save.
        let present = Set((listing.map(pictures) ?? []).map(\.name)).union(unsavedPictures.keys)
        // Added again, so it is a picture like any other.
        for name in present where !leaving.contains(name) { records.removed[name] = nil }
        records.unused = records.unused.filter { present.contains($0.key) }
        if present.isEmpty && leaving.isEmpty && removedElsewhere.isEmpty { return [] }
        let inBook = Self.mentions(in: shown)
        noteRemovedElsewhere(in: &records, listing, inBook, now: options.now)
        let candidates = present.filter { !inBook.contains($0.fingerprint) && !damaged.contains(PartPath.asset($0)) }
        if candidates.isEmpty && leaving.isEmpty {
            records.unused = [:]
            return []
        }

        var due: Set<AssetName> = []
        do {
            let uses = try pictureUses(listing)
            let unused = Set(candidates.filter { uses.versions[$0.fingerprint] == nil && !uses.elsewhere.contains($0.fingerprint) })
            records.unused = uses.isAll ? records.unused.filter { unused.contains($0.key) } : [:]
            for name in unused where uses.isAll && records.noteUnused(name, now: options.now) { due.insert(name) }
            due.subtract(leaving)
            if !due.isEmpty || !leaving.isEmpty {
                if let listing, options.isInConflict(listing.root) { throw PictureDoubt.inConflict }
                guard let ask = options.pictureNeeds else { throw PictureDoubt.notAsked }
                let needs = try ask()
                for name in due where needs.isUncertain || needs.waiting.contains(name.fingerprint) || needs.own.contains(name.fingerprint) {
                    due.remove(name)
                    records.unused[name] = nil
                }
                for name in leaving {
                    if inBook.contains(name.fingerprint) { throw PictureDoubt.isShown }
                    if needs.waiting.contains(name.fingerprint) || uses.elsewhere.contains(name.fingerprint) { throw PictureDoubt.isWaitedFor }
                }
            }
        } catch {
            // The author asked for it, so they hear why not. Otherwise the picture simply stays, and its time begins again.
            if !leaving.isEmpty { throw error }
            records.unused = [:]
            return []
        }
        let gone = due.union(leaving), now = Date(timeIntervalSince1970: options.now.timeIntervalSince1970.rounded(.down))
        for name in gone {
            records.unused[name] = nil
            records.removed[name] = PictureRecords.Removed(date: now)
        }
        return Set(gone.map(PartPath.asset))
    }
}
