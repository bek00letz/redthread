import Foundation
import ProjectModel
import Renaming
import StoryMemory
import Testing

/// How much the author is asked. Run by hand, on a novel in the public domain: `RENAME_ASKED=file swift test --filter AskingTests`.
/// The file gets every place that is asked about or sure, one to a line, so that two states of the rules can be compared.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["RENAME_ASKED"] != nil))
struct AskingTests {
    @Test func novel() async throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../..")
        let text = try String(contentsOf: root.appending(path: "Engine/Fixtures/pride-and-prejudice.txt"), encoding: .utf8)
        var lines = "", table = "| Name | Places | Asked, nothing settled | Asked, first name settled |\n|---|--:|--:|--:|\n"
        for (full, first, new) in [
            ("Elizabeth Bennet", "Elizabeth", "Signe Vos"), ("Jane Bennet", "Jane", "Edda Holm"), ("Charlotte Lucas", "Charlotte", "Ada Rask"),
            ("Lydia Bennet", "Lydia", "Nell Orme"), ("Georgiana Darcy", "Georgiana", "Tilly Reed"),
        ] {
            var asked: [String] = [], places = 0
            let story = try Story(text, rename: "\(full) > \(new); \(first) > \(new)", people: "\(full); \(first) = \(full)")
            let record = await story.record(), entity = try #require(record.entity(story.item)), name = NewName(for: entity, in: record, to: new)
            print(first, "is called", entity.names.map(\.text), "beside", record.entities.filter { $0.id != entity.id && $0.names.contains { $0.text.contains(first) } }.map(\.label))
            // As the app does it: if every "Jane" is this one, so is every "Jane Bennet".
            for only in ["", first] {
                let settled = only.isEmpty ? [] : Set(name.forms.map(\.old).filter { $0.split(separator: " ").contains { $0 == first } })
                let plan = Renamer().plan(name, in: story.project, record: record, settled: settled)
                let sure = plan.sure.filter { $0.passage != nil && $0.old.contains(first) }, look = plan.look.filter { $0.passage != nil && $0.old.contains(first) }
                places = sure.count + look.count
                asked.append(String(format: "%d (%.0f in 100)", look.count, 100 * Double(look.count) / Double(max(1, places))))
                let texts = Dictionary(story.project.texts.map { ($0.place, $0.text.string) }, uniquingKeysWith: { one, _ in one })
                for (title, list) in [("sure", sure), ("asked", look)] {
                    for entry in list {
                        let units = Array(texts[entry.place]!.utf16), low = max(0, entry.range.lowerBound - 50), high = min(units.count, entry.range.upperBound + 30)
                        let near = String(decoding: units[low..<entry.range.lowerBound], as: UTF16.self) + "[" + entry.old + "]" + String(decoding: units[entry.range.upperBound..<high], as: UTF16.self)
                        lines += "\(first)\t\(only.isEmpty ? "open" : "settled")\t\(title)\t\(near)\t\(title == "sure" ? "" : entry.reasons.map { String("\($0)".prefix(24)) }.joined(separator: ", "))\n"
                    }
                }
            }
            table += "| \(full) | \(places) | \(asked[0]) | \(asked[1]) |\n"
        }
        print(table)
        try lines.write(toFile: ProcessInfo.processInfo.environment["RENAME_ASKED"]!, atomically: true, encoding: .utf8)
    }
}
