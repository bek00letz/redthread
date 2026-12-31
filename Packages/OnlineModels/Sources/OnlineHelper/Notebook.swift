import Foundation
import OnlineModels

/// Where the helper keeps what the author said yes to and what was sent. Tests have an invented one.
public protocol Notebook: Sendable {
    /// Nil if nothing was written under this name yet.
    func read(_ name: String) throws -> Data?
    func write(_ data: Data, _ name: String) throws
    /// Puts away what can't be read, so that something new can be written and the old isn't lost.
    func setAside(_ name: String) throws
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
        try data.write(to: file(name), options: .atomic)
    }

    public func setAside(_ name: String) throws {
        try FileManager.default.moveItem(at: file(name), to: folder.appending(path: "\(name) unreadable \(UUID().uuidString).json"))
    }
}

/// What the helper remembers. Everything is written before it counts, so nothing is sent that isn't noted.
struct Memory {
    private enum Name { static let yeses = "yeses", sent = "sent" }

    let notebook: any Notebook

    func yeses() throws -> [Yes] { try read(Name.yeses) }
    func sent() throws -> [Sent] { try read(Name.sent) }

    func yes(_ book: String, _ address: ServiceAddress) throws -> Yes? {
        book.isEmpty ? nil : try yeses().first { $0.book == book && $0.address == address }
    }

    func allow(_ book: String, _ address: ServiceAddress, words: Int, at now: Date) throws {
        guard try !goOn(book, address, words: words) else { return }
        try write(yeses() + [Yes(book: book, address: address, given: now, left: Yes.most(shown: words))], Name.yeses)
    }

    /// The author saw how much it is now. What was left from before doesn't count on top.
    /// - Returns: false if there is no yes.
    func goOn(_ book: String, _ address: ServiceAddress, words: Int) throws -> Bool {
        guard let yes = try yes(book, address) else { return false }
        try leave(Yes.most(shown: words), of: yes)
        return true
    }

    func spend(_ words: Int, of yes: Yes) throws { try leave(yes.left - words, of: yes) }

    private func leave(_ words: Int, of yes: Yes) throws {
        try write(yeses().map { one in
            var one = one
            if one.book == yes.book, one.address == yes.address { one.left = words }
            return one
        }, Name.yeses)
    }

    func forbid(_ book: String, _ address: ServiceAddress) throws {
        try write(yeses().filter { $0.book != book || $0.address != address }, Name.yeses)
    }

    /// Adds to the line of the same job, model and day, or begins one.
    func note(_ line: Sent) throws {
        var all = try sent()
        if let index = all.lastIndex(where: { $0.isSameLine(as: line) }) {
            all[index].last = max(all[index].last, line.last)
            all[index].questions += line.questions
            all[index].words += line.words
            all[index].used = all[index].used + line.used
        } else {
            all.append(line)
        }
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
}

private func + (one: Used, other: Used) -> Used {
    func sum(_ one: Int?, _ other: Int?) -> Int? { one == nil && other == nil ? nil : (one ?? 0) + (other ?? 0) }
    return Used(read: sum(one.read, other.read), written: sum(one.written, other.written))
}
