import Foundation

/// The parts of one Word file and how they point to each other.
/// Nothing is written to disk and nothing outside the file is ever opened, whatever its links say.
final class WordArchive {
    struct Link {
        /// The last word of the relationship type, the same in both variants of the format.
        var type: String
        var target: String
        var isExternal: Bool
    }

    let limits: ReadingLimits
    private let zip: ZipReader
    /// How much may still be unpacked.
    private(set) var remaining: Int
    /// Every part somebody asked for, as the archive spells it.
    private var opened: Set<String> = []
    private(set) var mainPart = "word/document.xml"

    init(_ data: Data, limits: ReadingLimits = .standard) throws {
        self.limits = limits
        guard !data.isEmpty else { throw WordFileError.empty }
        guard data.count <= limits.fileBytes else { throw WordFileError.tooLarge }
        try WordArchive.checkBeginning(data)
        zip = try ZipReader(data, limits: limits)
        remaining = limits.allBytes
        try findMainPart()
    }

    private static func checkBeginning(_ data: Data) throws {
        let start = [UInt8](data.prefix(1024))
        if start.starts(with: [0xD0, 0xCF, 0x11, 0xE0]) {
            // The container of old Word files, also wrapped around new ones that have a password.
            let name = Data("EncryptedPackage".utf16.flatMap { [UInt8(truncatingIfNeeded: $0), UInt8($0 >> 8)] })
            throw data.range(of: name) == nil ? WordFileError.notWord(.olderWord) : WordFileError.passwordProtected
        }
        if start.starts(with: [0x50, 0x4B]) { return }
        let text = String(decoding: start, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if text.hasPrefix("{\\rtf") { throw WordFileError.notWord(.richText) }
        if text.hasPrefix("%pdf") { throw WordFileError.notWord(.pdf) }
        if text.hasPrefix("<!doctype html") || text.hasPrefix("<html") { throw WordFileError.notWord(.webPage) }
        throw WordFileError.notWord(.unknown)
    }

    private func findMainPart() throws {
        if let link = try links(of: "").values.first(where: { $0.type == "officeDocument" && !$0.isExternal }) {
            mainPart = WordArchive.resolve(link.target, from: "")
        }
        guard zip.entries[ZipReader.key(mainPart)] == nil else {
            if mainPart.lowercased().hasPrefix("xl/") || mainPart.lowercased().hasPrefix("ppt/") {
                throw WordFileError.notWord(.spreadsheetOrSlides)
            }
            return
        }
        if zip.entries.keys.contains(where: { $0.hasSuffix(".iwa") || $0 == "index.zip" || $0 == "index.xml" }) {
            throw WordFileError.notWord(.pages)
        }
        if let type = try inWords({ try zip.read("mimetype", limit: 1024) }),
           String(decoding: type, as: UTF8.self).contains("opendocument") {
            throw WordFileError.notWord(.openDocument)
        }
        throw zip.entries["[content_types].xml"] == nil ? WordFileError.notWord(.unknown) : WordFileError.damaged
    }

    var holdsMacros: Bool { zip.entries.keys.contains { $0.hasSuffix("vbaproject.bin") } }

    /// The parts nobody asked for yet, in a fixed order.
    var unopened: [String] { zip.entries.filter { !opened.contains($0.key) }.map(\.value.name).sorted() }

    /// Counts a part as dealt with, for one that is left out as a whole.
    func pass(_ part: String) { opened.insert(ZipReader.key(part)) }

    private var sizes: [String: Int] = [:]

    func read(_ part: String, limit: Int) throws -> Data? {
        pass(part)
        // A part that is read a second time takes no more room than it did.
        let key = ZipReader.key(part), before = sizes[key] ?? 0
        let data = try inWords { try zip.read(part, limit: min(limit, remaining + before)) }
        remaining -= (data?.count ?? 0) - before
        sizes[key] = data?.count ?? 0
        return data
    }

    func xml(
        _ part: String, streaming name: String? = nil, onChild: ((XMLNode) throws -> Void)? = nil
    ) throws -> XMLNode? {
        guard let data = try read(part, limit: limits.textPartBytes) else { return nil }
        return try XMLReader.read(data, limits: limits, streaming: name, onChild: onChild)
    }

    /// What a part points to. An empty name means the file as a whole.
    func links(of part: String) throws -> [String: Link] {
        let folder = part.contains("/") ? String(part[..<part.lastIndex(of: "/")!]) + "/" : ""
        let name = part.split(separator: "/").last.map(String.init) ?? ""
        guard let root = try xml("\(folder)_rels/\(name).rels") else { return [:] }
        var found: [String: Link] = [:]
        for node in root.children where node.name == "rel:Relationship" {
            guard let id = node["Id"], let target = node["Target"] else { continue }
            let type = node["Type"]?.split(separator: "/").last.map(String.init) ?? ""
            found[id] = Link(type: type, target: target, isExternal: node["TargetMode"]?.lowercased() == "external")
        }
        return found
    }

    /// The name of a part a link leads to. Steps upwards stop at the top of the file.
    static func resolve(_ target: String, from part: String) -> String {
        let plain = (target.removingPercentEncoding ?? target).replacingOccurrences(of: "\\", with: "/")
        var steps = plain.hasPrefix("/") ? [] : part.split(separator: "/").dropLast().map(String.init)
        for step in plain.split(separator: "/") {
            switch step {
            case ".": break
            case "..": _ = steps.popLast()
            default: steps.append(String(step))
            }
        }
        return steps.joined(separator: "/")
    }
}
