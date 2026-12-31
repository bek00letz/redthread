import Foundation

/// What can be told about a Pages document without understanding it. What is inside is Apple's own and not described
/// anywhere, so its words are never read here. Pages makes a Word copy, and that is read.
public enum PagesFile {
    public static let ending = "pages"

    public static func isOne(_ file: URL) -> Bool { file.pathExtension.lowercased() == ending }

    /// A password leaves its own small files beside the content, in a document that is a folder and in one that is a single
    /// file. False only means that no such file is there.
    public static func isLocked(_ file: URL) -> Bool {
        let signs: Set<String> = [".iwpv2", ".iwpv", ".iwph"]
        if let inside = try? FileManager.default.contentsOfDirectory(atPath: file.path) { return !signs.isDisjoint(with: inside) }
        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe), let zip = try? ZipReader(data, limits: .standard) else { return false }
        return !signs.isDisjoint(with: zip.entries.keys)
    }
}
