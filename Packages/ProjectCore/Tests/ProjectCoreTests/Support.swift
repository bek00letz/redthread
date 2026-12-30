import Foundation
import ProjectFile
import ProjectModel
import Testing

/// A folder for one test, removed afterwards.
final class TemporaryFolder {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appending(path: "project-core-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    func file(_ name: String) -> URL { url.appending(path: name, directoryHint: .isDirectory) }
}

extension IdentityMaker {
    static func repeatable(_ seed: UInt64 = 1) -> IdentityMaker { IdentityMaker(RepeatableGenerator(seed: seed)) }
}

extension Project {
    /// The project written as files and read again, without touching the disk.
    func throughFiles() throws -> (project: Project, notices: [Notice]) {
        let parts = ProjectParts.encode(self).mapValues { json in
            Result<JSON, any Error> { try JSON(data: json.data) }
        }
        return ProjectParts.decode(parts, fallbackID: id)
    }

    /// Everything the author wrote about scenes, wherever it is kept now.
    var sceneRecords: Set<SceneRecord> {
        var found: Set<SceneRecord> = []
        for section in sections.values {
            found.formUnion(section.header.absorbedScenes)
            for scene in section.scenes { found.formUnion(scene.header.allRecords) }
        }
        return found
    }
}

extension ProjectSection {
    /// The nearest position at or before this one that is not inside a character's surrogate pair.
    func safePosition(_ position: Int) -> Int {
        let place = location(at: min(max(position, 0), length - 1))
        return (self.position(of: place.block) ?? 0) + place.offset
    }

    /// The same section with nothing in it, to prove a reading does not lean on the model.
    var emptied: ProjectSection { ProjectSection(header: header) }
}

extension CalendarDay: ExpressibleByStringLiteral {
    public init(stringLiteral value: String) { self = CalendarDay(value)! }
}

/// Compares byte by byte. Swift's own comparison would let a changed accent through.
func sameBytes(_ left: String, _ right: String) -> Bool {
    left.utf8.elementsEqual(right.utf8)
}

/// A tiny real PNG, different for every number.
func smallPicture(_ number: Int) -> Data {
    let header: [UInt8] = [
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0x0D, 0x49, 0x48, 0x44, 0x52,
        0, 0, 0, 1, 0, 0, 0, 1, 8, 0, 0, 0, 0, 0x3A, 0x7E, 0x9B, 0x55,
    ]
    return Data(header) + withUnsafeBytes(of: number.littleEndian) { Data($0) }
}
