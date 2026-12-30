import Foundation
import InventedText
import ProjectFile
import ProjectModel
@testable import ProjectSession

/// Writes, moves and deletes at random, through the session, the way an author would over months.
@MainActor
struct RandomChanges {
    var dice: InventedText.Dice
    let session: ProjectSession

    init(_ seed: UInt64, _ session: ProjectSession) {
        dice = InventedText.Dice(seed)
        self.session = session
    }

    private mutating func number(_ range: Range<Int>) -> Int { Int.random(in: range, using: &dice) }

    mutating func make(_ count: Int) throws {
        for _ in 0..<count { try one() }
    }

    private mutating func one() throws {
        let roll = number(0..<18), text = InventedText.sentence(&dice)
        let sections = session.project.outline.all
        guard let id = sections.randomElement(using: &dice), let section = session.project.sections[id] else { return }
        let start = section.location(at: number(0..<section.length)), end = section.location(at: number(0..<section.length))
        let places = [start, end].map { (section.position(of: $0.block) ?? 0) + $0.offset }.sorted()
        let scenes = session.project.sections.values.flatMap(\.scenes).map(\.id).sorted { "\($0)" < "\($1)" }
        let scene = scenes.randomElement(using: &dice), index = number(0..<4)
        let zone = OutlineZone.allCases.randomElement(using: &dice) ?? .body
        let label = session.project.labels.randomElement(using: &dice)?.id
        let subject = scene.map { index < 2 ? Subject(form: .scene, uuid: $0.uuid) : Subject(form: .section, uuid: id.uuid) }
        try session.change("Random") { project, ids in
            switch roll {
            case 0, 1, 2: try project.type(text, replacing: places[0]..<places[0], in: id, ids: &ids)
            case 3: try project.type("\n", replacing: places[0]..<places[0], in: id, ids: &ids)
            case 4: try project.type("", replacing: places[0]..<places[1], in: id, ids: &ids)
            case 5: try project.addSection(role: index == 0 ? .part : .chapter, title: ExactString(text), in: zone, ids: &ids)
            case 6: if sections.count > 1 { try project.deleteSection(id) }
            case 7: try project.moveSection(id, to: zone, at: index)
            case 8: try project.splitScene(at: places[0], in: id, ids: &ids)
            case 9: if let scene { try project.moveScene(scene, to: id, at: index, ids: &ids) }
            case 10: try project.updateSection(id) { $0.note = ExactString(text); $0.title = index == 0 ? "" : $0.title }
            case 11: project.addLabel(name: ExactString(index < 2 ? "Again" : text), color: .palette("sky"), at: index, ids: &ids)
            case 12: if let label { try project.removeLabel(label) }
            case 13, 14: if let subject { try project.setLabel(label, of: subject) }
            case 15:
                project.wordTarget = index * 1_000
                project.dayTarget = index * 100
                try project.updateSection(id) { $0.wordTarget = index * 10 }
            case 16:
                let passage = project.passage(in: start.block, start.offset..<(start.offset + 9))
                project.addDecision(.isA, passages: passage.map { [$0] } ?? [], answer: "person", ids: &ids)
            default: try project.mark(places[0]..<places[1], in: id) { $0.styles.insert(.emphasis) }
            }
            return nil
        }
    }
}

/// A small drive of its own, to fill up or take away. Only on GitHub, because it appears on the whole Mac.
final class SmallDrive {
    static let isAllowed = ProcessInfo.processInfo.environment["CI"] != nil
    let url: URL
    private let image: URL

    init(in folder: URL, megabytes: Int = 12) throws {
        let name = "Small-\(UUID().uuidString.prefix(8))"
        image = folder.appending(path: "\(name).dmg")
        url = URL(filePath: "/Volumes/\(name)", directoryHint: .isDirectory)
        try Self.run(["create", "-size", "\(megabytes)m", "-fs", "HFS+", "-volname", name, image.path])
        try connect()
    }

    deinit { try? disconnect() }

    func connect() throws { try Self.run(["attach", "-nobrowse", "-noautoopen", image.path]) }
    func disconnect() throws { try Self.run(["detach", "-force", url.path]) }

    /// Leaves no room for even a small file.
    func fill() throws {
        let filler = url.appending(path: "filler")
        FileManager.default.createFile(atPath: filler.path, contents: nil)
        let file = try FileHandle(forWritingTo: filler)
        for size in [1 << 20, 1 << 12] {
            while (try? file.write(contentsOf: Data(count: size))) != nil {}
        }
        try? file.close()
    }

    func makeRoom() throws { try FileManager.default.removeItem(at: url.appending(path: "filler")) }

    private static func run(_ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/hdiutil")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        if process.terminationStatus != 0 { throw CocoaError(.fileWriteUnknown) }
    }
}
