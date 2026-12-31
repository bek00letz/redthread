import CryptoKit
import Darwin
import Foundation
import ProjectFile
import ProjectModel

/// This Mac's own copy of the parts the author chose to keep instead of waiting for a newer one, for one file.
///
/// It is written before each save, so there is no moment in which only the file has what was written. When the newer one
/// lands on it while the book is closed, opening the book makes a version of this. It goes once nothing can land any more
/// and the file has it.
struct KeptParts {
    private struct Contents: Codable {
        /// The address of the project's file. A copy of the project can be in another state.
        var file: String
        var parts: [KeptPart]
    }

    /// Holds the author's text, so it goes when they throw the project away.
    private let folder: URL
    private let address: String
    private var list: URL { folder.appending(path: "parts.json") }
    private func file(_ picture: AssetName) -> URL { folder.appending(path: "\(picture)") }

    init(_ id: ProjectID, at url: URL, in folders: WorkFolders) {
        address = url.standardizedFileURL.path
        let name = SHA256.hash(data: Data(address.utf8)).prefix(12).map { String($0 >> 4, radix: 16) + String($0 & 15, radix: 16) }.joined()
        folder = folders.kept(id).appending(path: name, directoryHint: .isDirectory)
    }

    private init(_ folder: URL, for address: String) { (self.folder, self.address) = (folder, address) }

    private static func contents(_ folder: URL) -> Contents? {
        guard let data = try? Data(contentsOf: folder.appending(path: "parts.json")) else { return nil }
        return try? JSONDecoder().decode(Contents.self, from: data)
    }

    private var parts: [KeptPart] {
        guard let contents = Self.contents(folder), contents.file == address else { return [] }
        return contents.parts
    }

    // MARK: Saving

    /// Before a save. What was kept of other parts stays until the save is done.
    func write(_ package: ProjectPackage) throws {
        let new = package.keptParts
        if new.isEmpty { return }
        let old = parts, paths = Set(new.map(\.path)), all = old.filter { !paths.contains($0.path) } + new
        if all == old { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in Set(new.flatMap(\.pictures)) where !FileManager.default.fileExists(atPath: file(name).path) {
            // One that isn't here can't be kept, and the text matters more.
            if let data = try? package.picture(name) { try SafeFile.write(data, to: file(name)) }
        }
        try store(all)
    }

    /// After a save: what the author still stands by. The rest is in the file.
    func settle(_ package: ProjectPackage) {
        let old = parts
        if old.isEmpty { return }
        let left = old.filter { package.passedOver[$0.path] == $0.expected || package.isMissing($0) }
        if left.isEmpty { return forget() }
        if left != old { try? store(left) }
        let names = Set(left.flatMap(\.pictures).map(\.description)).union([list.lastPathComponent])
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where !names.contains(name) {
            try? FileManager.default.removeItem(at: folder.appending(path: name))
        }
    }

    private func store(_ parts: [KeptPart]) throws {
        try SafeFile.write(try JSONEncoder().encode(Contents(file: address, parts: parts)), to: list)
    }

    private func forget() {
        try? FileManager.default.removeItem(at: folder)
        // Only if there is none for another copy of the project.
        rmdir(folder.deletingLastPathComponent().path)
    }

    // MARK: Opening

    /// The newer one can have landed while the book was closed. What was here is a version then, in the file before anyone
    /// sees the book. If that can't be written now, it goes with the next save, and this copy stays until one is done.
    func bringBack(into package: inout ProjectPackage, _ memory: inout WindowMemory, folders: WorkFolders) {
        guard package.access == .editable, let url = package.location else { return }
        follow(&memory, at: folders.place(package.project.id))
        let parts = parts
        if parts.isEmpty { return }
        var copy = package, ids = IdentityMaker()
        memory.decide(for: &copy, at: address)
        guard copy.bringBack(parts, named: ExactString(ProjectSession.keptName), at: .now, ids: &ids) else {
            package.bringBack(parts, named: "", at: .now, ids: &ids)
            return settle(copy)
        }
        for name in Set(parts.flatMap(\.pictures)) where !copy.hasPicture(name) {
            if let data = try? Data(contentsOf: file(name)) { _ = try? copy.addPicture(data, fileExtension: name.fileExtension) }
        }
        var saved = copy
        guard (try? saved.save(to: url, options: SaveOptions(safeFolder: folders.arriving))) != nil else { return package = copy }
        settle(saved)
        // As any other file that is opened, so the journal and everything after it need no word of this.
        package = (try? ProjectPackage.open(url)) ?? saved
        package.bringBack(parts, named: "", at: .now, ids: &ids)
    }

    // MARK: The file moved

    /// The file can be moved or renamed while the book is closed. What was kept for one that isn't anywhere now is for this one.
    /// So is what the author decided about it. One on a drive that isn't connected still has its own.
    /// - Parameter place: where the memory is on disk. It goes first, so after a crash in between this is done again.
    private func follow(_ memory: inout WindowMemory, at place: URL) {
        let all = folder.deletingLastPathComponent()
        if Self.contents(folder) != nil { return }
        for other in (try? FileManager.default.contentsOfDirectory(at: all, includingPropertiesForKeys: nil)) ?? [] {
            guard let old = Self.contents(other)?.file, JournalClaims.isGone(old) else { continue }
            memory.move(from: old, to: address)
            guard (try? memory.write(to: place)) != nil else { return }
            return KeptParts(other, for: old).move(to: self)
        }
    }

    func move(to other: KeptParts) {
        let parts = parts
        if parts.isEmpty { return }
        try? FileManager.default.removeItem(at: other.folder)
        guard (try? FileManager.default.moveItem(at: folder, to: other.folder)) != nil else { return }
        try? other.store(parts)
    }
}
