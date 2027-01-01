import Foundation
import ProjectFile
import ProjectModel

/// Where the app keeps its own working files on this Mac. None of it is ever inside a project.
public struct WorkFolders: Sendable, Hashable {
    public let root: URL
    /// The ending of a project's file name. It comes from the app's configuration.
    public let fileExtension: String

    /// Where a project goes that the author throws away.
    public let trash: Trash

    public enum Trash: Hashable, Sendable {
        /// The one in the Dock, where the author can take it out again.
        case system
        case folder(URL)
    }

    /// - Parameter trash: the app says `system`. Without it nothing leaves the working folder.
    public init(root: URL, fileExtension: String, trash: Trash? = nil) {
        self.root = root
        self.fileExtension = fileExtension
        self.trash = trash ?? .folder(root.appending(path: "Thrown away", directoryHint: .isDirectory))
    }

    /// Journals that are damaged, whole, until the author has no more use for them.
    var setAside: URL { root.appending(path: "Set aside", directoryHint: .isDirectory) }

    @Sendable func throwAway(_ url: URL) throws {
        switch trash {
        case .system: try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        case .folder(let folder):
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: url, to: folder.appending(path: "\(UUID().uuidString) \(url.lastPathComponent)"))
        }
    }

    /// Writing that was not saved before a crash.
    var journals: URL { root.appending(path: "Journals", directoryHint: .isDirectory) }
    /// Projects the author has not named yet. Each has a folder of its own.
    var drafts: URL { root.appending(path: "Drafts", directoryHint: .isDirectory) }
    /// Where the author was in each project.
    var places: URL { root.appending(path: "Places", directoryHint: .isDirectory) }

    /// Which projects this Mac knows, one small file for each. Losing it loses only the list.
    var library: URL { root.appending(path: "Library", directoryHint: .isDirectory) }

    /// Finished files on their way to a drive that cannot exchange two folders in one step.
    var arriving: URL { root.appending(path: "Arriving", directoryHint: .isDirectory) }

    /// What is remembered about the files projects were made from, one folder for each project.
    var arrivals: URL { root.appending(path: "Arrivals", directoryHint: .isDirectory) }

    /// Notes about where a project came from, such as what did not come across. They belong to this Mac, and go
    /// when the author throws an unnamed project away.
    public func arrival(_ id: ProjectID) -> URL { arrivals.appending(path: "\(id)", directoryHint: .isDirectory) }

    /// What was found by reading each project, so it need not be read again.
    var readings: URL { root.appending(path: "Readings", directoryHint: .isDirectory) }

    /// What this Mac remembers of reading a project. Losing it costs time and nothing else. It holds names from the
    /// text, so it goes when the author throws the project away, with a name or without.
    public func reading(_ id: ProjectID) -> URL { readings.appending(path: "\(id).json") }

    /// Which files of a project this Mac knows again (`BookFile`). There are no words in it. Losing it costs a question.
    func files(_ id: ProjectID) -> URL { root.appending(path: "Files", directoryHint: .isDirectory).appending(path: "\(id).json") }

    func draftFolder(_ id: ProjectID) -> URL { drafts.appending(path: "\(id)", directoryHint: .isDirectory) }

    func draftFile(_ id: ProjectID) -> URL {
        draftFolder(id).appending(path: "Draft.\(fileExtension)", directoryHint: .isDirectory)
    }

    /// What the author chose to keep where a newer part may still come (`KeptParts`), one folder for each project.
    func kept(_ id: ProjectID) -> URL {
        root.appending(path: "Kept", directoryHint: .isDirectory).appending(path: "\(id)", directoryHint: .isDirectory)
    }

    func place(_ id: ProjectID) -> URL { places.appending(path: "\(id).json") }

    /// Removes everything this Mac keeps about a project without a name, once its text is in the Trash, in a file of
    /// its own, or there never was any.
    func forgetUnnamed(_ id: ProjectID) {
        for leftover in [draftFolder(id), place(id), arrival(id), reading(id), files(id), kept(id)] { try? FileManager.default.removeItem(at: leftover) }
    }

    /// Clears away what an earlier launch left empty, or was stopped from clearing away.
    public func tidy() {
        JournalClaims.tidy(self)
        for id in unnamedProjects() {
            let addresses = (named(id).map { [$0.file] } ?? []) + JournalClaims.addresses(of: id, in: self)
            for file in addresses { forgetNamedDraft(id, nowAt: file) }
        }
    }

    // MARK: Pictures that a project without a name is still missing

    /// Writes down which pictures a project shows that nobody on this Mac could give it when it was made. Only the file of a
    /// book has them, so that keeps them (`JournalClaims.pictures`) until it has handed them over.
    func noteMissing(_ pictures: Set<AssetName>, in id: ProjectID) throws {
        if pictures.isEmpty {
            try? FileManager.default.removeItem(at: missingFile(id))
        } else {
            try Data(pictures.map(\.description).sorted().joined(separator: "\n").utf8).write(to: missingFile(id), options: .atomic)
        }
    }

    private func missingFile(_ id: ProjectID) -> URL { draftFolder(id).appending(path: "missing pictures") }

    /// - Throws: if a note is there and can't be read.
    func missingPictures(of id: ProjectID) throws -> Set<AssetName> {
        do {
            return Set(try String(contentsOf: missingFile(id), encoding: .utf8).split(separator: "\n").compactMap { AssetName(String($0)) })
        } catch CocoaError.fileReadNoSuchFile { return [] }
    }

    /// The file of a book is here, so it gives projects without a name what they are missing. One that is open, or can't be
    /// written now, gets it the next time.
    func handOverPictures(from book: ProjectPackage) {
        for id in unnamedProjects() {
            guard let missing = try? missingPictures(of: id), missing.contains(where: book.hasPicture), id != book.project.id,
                  !JournalClaims.isUnnamedInUse(id, in: self), var draft = try? ProjectPackage.open(draftFile(id)), draft.access == .editable
            else { continue }
            var left = missing
            for name in missing where book.hasPicture(name) {
                guard let data = try? book.picture(name), (try? draft.addPicture(data, fileExtension: name.fileExtension)) == name else { continue }
                left.remove(name)
            }
            if left != missing, (try? draft.save()) != nil { try? noteMissing(left, in: id) }
        }
    }

    // MARK: A draft that was given a name

    /// Says in the folder of a draft that it has a file of its own by now. It comes before the draft goes, so if the app
    /// is stopped in between it is known that the draft is only left over.
    /// - Parameter state: which state of the draft that is. If the author writes on in it, it is a project again.
    func noteNamed(_ id: ProjectID, at url: URL, state: String?) {
        guard FileManager.default.fileExists(atPath: draftFolder(id).path) else { return }
        try? Data("\(state ?? "")\n\(url.standardizedFileURL.path)".utf8).write(to: namedFile(id), options: .atomic)
    }

    private func namedFile(_ id: ProjectID) -> URL { draftFolder(id).appending(path: "named") }

    private func named(_ id: ProjectID) -> (state: String, file: URL)? {
        guard let note = try? String(contentsOf: namedFile(id), encoding: .utf8), let end = note.firstIndex(of: "\n") else { return nil }
        return (String(note[..<end]), URL(filePath: String(note[note.index(after: end)...]), directoryHint: .isDirectory))
    }

    /// Removes the draft of a project that has a file by now. Without a note that says so, only one that has nothing the
    /// file doesn't have.
    func forgetNamedDraft(_ id: ProjectID, nowAt file: URL) {
        guard FileManager.default.fileExists(atPath: draftFolder(id).path), !JournalClaims.isUnnamedInUse(id, in: self),
              let there = try? ProjectPackage.open(file), there.project.id == id, there.access == .editable
        else { return }
        let draft = try? ProjectPackage.open(draftFile(id)), note = named(id)
        // One that can't be read is not one that isn't there.
        if draft == nil, FileManager.default.fileExists(atPath: draftFile(id).path) { return }
        if note?.file.path != file.standardizedFileURL.path || note?.state != draft?.savedState ?? "" {
            guard JournalClaims.unnamed(id, in: self).isEmpty, let draft, draft.project == there.project,
                  Set(draft.versions().versions.map(\.id)).isSubset(of: there.versions().versions.map(\.id))
            else { return }
        }
        try? FileManager.default.removeItem(at: draftFolder(id))
    }

    /// Projects whose file is gone while this Mac still holds writing that never reached it, with the name the file had.
    /// `OpenedProject.openMissing` brings them back.
    public func strandedProjects() -> [(id: ProjectID, name: String)] { JournalClaims.stranded(in: self) }

    /// Every project that was never given a name and place, oldest first.
    public func unnamedProjects() -> [ProjectID] {
        let folders = (try? FileManager.default.contentsOfDirectory(
            at: drafts, includingPropertiesForKeys: [.creationDateKey]
        )) ?? []
        return folders.compactMap { folder -> (ProjectID, Date)? in
            guard let id = ProjectID(folder.lastPathComponent) else { return nil }
            let created = try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate
            return (id, created ?? .distantPast)
        }
        .sorted { ($0.1, $0.0.description) < ($1.1, $1.0.description) }
        .map(\.0)
    }
}
