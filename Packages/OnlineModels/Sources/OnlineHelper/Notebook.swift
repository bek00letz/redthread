import Foundation
import OnlineModels

/// Where the helper keeps what the author said yes to and what was sent. Tests have an invented one.
public protocol Notebook: Sendable {
    /// Nil if nothing was written under this name yet.
    func read(_ name: String) throws -> Data?
    func write(_ data: Data, _ name: String) throws
    /// Puts away what can't be read, so that something new can be written and the old isn't lost.
    func setAside(_ name: String) throws
    /// Whether anything of this name was ever put away.
    func hasSetAside(_ name: String) throws -> Bool
}

/// Two small files in the helper's own folder. It has no right to any other.
public struct FileNotebook: Notebook {
    let folder: URL

    public init(in folder: URL = .applicationSupportDirectory.appending(path: "Online models", directoryHint: .isDirectory)) { self.folder = folder }

    private func file(_ name: String) -> URL { folder.appending(path: name + ".json") }

    public func read(_ name: String) throws -> Data? {
        do { return try Data(contentsOf: file(name)) } catch CocoaError.fileReadNoSuchFile { return nil }
    }

    public func write(_ data: Data, _ name: String) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var file = file(name)
        try data.write(to: file, options: .atomic)
        // A yes that was taken back would be there again in an older copy of this file, so there is none.
        if name == Memory.Name.yeses {
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try file.setResourceValues(values)
        }
    }

    private static func aside(_ name: String) -> String { "\(name) unreadable " }

    public func setAside(_ name: String) throws {
        try FileManager.default.moveItem(at: file(name), to: folder.appending(path: Self.aside(name) + UUID().uuidString + ".json"))
    }

    public func hasSetAside(_ name: String) throws -> Bool {
        do { return try FileManager.default.contentsOfDirectory(atPath: folder.path).contains { $0.hasPrefix(Self.aside(name)) } } catch CocoaError.fileReadNoSuchFile { return false }
    }
}

/// What the helper remembers. Everything is written before it counts, so nothing is sent that isn't noted.
struct Memory {
    enum Name { static let yeses = "yeses", sent = "sent" }

    let notebook: any Notebook

    func yeses() throws -> [Yes] { try read(Name.yeses) }
    func sent() throws -> [Sent] { try read(Name.sent) }
    func areYesesWhole() throws -> Bool { try !notebook.hasSetAside(Name.yeses) }
    func isSentWhole() throws -> Bool { try !notebook.hasSetAside(Name.sent) }

    func yes(_ book: String, _ address: ServiceAddress) throws -> Yes? {
        book.isEmpty ? nil : try yeses().first { $0.book == book && $0.address == address }
    }

    func allow(_ book: String, _ address: ServiceAddress, words: Int, only: String?, at now: Date) throws {
        // A yes for everything isn't made smaller by one for a single job.
        if let before = try yes(book, address), before.only == nil {
            _ = try only == nil ? goOn(book, address, words: words) : allowMore(book, address, words: words)
            return
        }
        try write(yeses().filter { $0.book != book || $0.address != address } + [Yes(book: book, address: address, given: now, most: Yes.most(shown: words), only: only)], Name.yeses)
    }

    /// The author saw how much it is now. What was left from before doesn't count on top.
    /// - Returns: false if there is no yes, or only one for a single job.
    func goOn(_ book: String, _ address: ServiceAddress, words: Int) throws -> Bool {
        guard let yes = try yes(book, address), yes.only == nil else { return false }
        try change(yes) { ($0.most, $0.gone) = (Yes.most(shown: words), 0) }
        return true
    }

    /// - Returns: false if there is no yes.
    func allowMore(_ book: String, _ address: ServiceAddress, words: Int) throws -> Bool {
        guard let yes = try yes(book, address) else { return false }
        try change(yes) { $0.most = Count.limited($0.most + min(max(words, 0), Yes.few)) }
        return true
    }

    func spend(_ words: Int, of yes: Yes) throws { try change(yes) { $0.gone += words } }
    /// They never left. If the yes was taken back meanwhile, there is nothing to give back to.
    func giveBack(_ words: Int, to yes: Yes) throws { try change(yes) { $0.gone -= words } }

    private func change(_ yes: Yes, _ body: (inout Yes) -> Void) throws {
        try write(yeses().map { one in
            var one = one
            if one.book == yes.book, one.address == yes.address { body(&one) }
            return one
        }, Name.yeses)
    }

    /// - Parameter book: nil for all of them.
    func forbid(_ book: String?, _ address: ServiceAddress) throws {
        let all = try yeses(), left = all.filter { $0.address != address || book != nil && $0.book != book }
        if left != all { try write(left, Name.yeses) }
    }

    /// Changes the line of the same job, model and day, or begins one. A line with nothing in it goes.
    func note(_ line: Sent, _ body: (inout Sent) -> Void) throws {
        var all = try sent()
        let index = all.lastIndex { $0.isSameLine(as: line) } ?? all.endIndex
        if index == all.endIndex { all.append(line) }
        all[index].last = max(all[index].last, line.last)
        body(&all[index])
        if all[index].isEmpty { all.remove(at: index) }
        try write(all, Name.sent)
    }

    private func read<Entry: Decodable>(_ name: String) throws -> [Entry] {
        guard let data = try notebook.read(name) else { return [] }
        do { return try JSONDecoder().decode([Entry].self, from: data) } catch {
            // A yes nobody can read is no yes. The author is asked again.
            try notebook.setAside(name)
            return []
        }
    }

    private func write(_ entries: [some Encodable], _ name: String) throws { try notebook.write(JSONEncoder().encode(entries), name) }
}

private extension Sent {
    func isSameLine(as other: Sent) -> Bool {
        errand == other.errand && address == other.address && model == other.model && Calendar.current.isDate(first, inSameDayAs: other.first)
    }

    var isEmpty: Bool { questions == 0 && maybeQuestions == 0 && used == Used() }
}
