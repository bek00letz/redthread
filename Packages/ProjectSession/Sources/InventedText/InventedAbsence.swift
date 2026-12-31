#if DEBUG || INVENTED_TEXT
import Foundation
import ProjectModel
import ProjectSession

extension InventedText {
    /// Works on three scenes of the small novel, some days ago, and leaves it alone since.
    @MainActor
    public static func workAndLeave(_ session: ProjectSession, daysAgo: Int = 19, now: Date = .now) throws {
        let then = now.addingTimeInterval(-Double(daysAgo) * 86400), usual = session.clock
        session.clock = WritingClock(now: { then })
        defer { session.clock = usual }
        func write(_ words: String, _ title: ExactString, scene: Int) throws -> NoteOwner {
            guard let section = session.project.sections.values.first(where: { $0.title == title }), section.scenes.indices.contains(scene),
                  let block = section.scenes[scene].blocks.last, let start = section.position(of: block.id)
            else { throw EditError.noSuchSection }
            let end = start + block.length, id = section.id
            try session.change("Typing", at: .init(section: id, range: end..<end), isWriting: true) { project, ids in
                try project.type(words, replacing: end..<end, in: id, ids: &ids)
                let after = end + words.utf16.count
                return .init(section: id, range: after..<after)
            }
            return .scene(section.scenes[scene].id)
        }
        let bells = try write(" Nobody had asked who oiled them.", "Three bells for the door", scene: 0)
        try session.setNote("They ring for the ferry, not for the wind. Keep the reader unsure until the harbour.", of: bells, at: nil)
        _ = try write(" He counted the chairs again and came to a different number.", "The crossing", scene: 1)
        let lamp = try write(" It was hers, and it was dated tomorrow.", "The crossing", scene: 2)
        try session.setNote(
            "She already knows he read it. The lamp should go out before anyone says so.\n\nWhat does the room smell of? Paraffin, wet wool.",
            of: lamp, at: nil
        )
        session.memory.place = nil
    }
}
#endif
