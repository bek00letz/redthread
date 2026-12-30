import Darwin
import Foundation
import ProjectModel
import Testing
@testable import WordFiles

/// Time and memory for a book of 120,000 words. All words are invented or are a list of common ones.
@Suite("A long book", .serialized)
struct LongBookTests {
    private static let words = "the salt ferry left before dawn and nobody on the quay said a word about lamp or ledger while rain came in from open water".split(separator: " ").map(String.init)

    /// Memory this process holds right now, as Activity Monitor counts it.
    private static func memory() -> Int { usage().now }
    private static func lifetimePeak() -> Int { usage().peak }

    private static func usage() -> (now: Int, peak: Int) {
        var info = rusage_info_v4()
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) }
        }
        return status == 0 ? (Int(info.ri_phys_footprint), Int(info.ri_lifetime_max_phys_footprint)) : (0, 0)
    }

    private static func measured<T>(_ name: String, _ work: () throws -> T) rethrows -> T {
        let before = memory()
        nonisolated(unsafe) var highest = before
        let watch = DispatchSource.makeTimerSource(queue: .global(qos: .userInteractive))
        watch.schedule(deadline: .now(), repeating: .milliseconds(2))
        watch.setEventHandler { highest = max(highest, memory()) }
        watch.resume()
        let clock = ContinuousClock()
        let start = clock.now
        let result = try work()
        let time = start.duration(to: clock.now)
        watch.cancel()
        let line = "| \(name) | \(time.formatted(.units(allowed: [.milliseconds]))) | \((highest - before) / 1_048_576) MB |"
        print("MEASURED \(line)")
        print("MEASURED most memory this whole test process ever held: \(lifetimePeak() / 1_048_576) MB")
        if let path = ProcessInfo.processInfo.environment["WORD_MEASURES"], !path.isEmpty {
            let old = (try? String(contentsOfFile: path, encoding: .utf8)) ?? "| 120,000 words | Time | Most extra memory |\n|---|---|---|\n"
            try? (old + line + "\n").write(toFile: path, atomically: true, encoding: .utf8)
        }
        return result
    }

    private static func book() throws -> Project {
        var ids = IdentityMaker.repeatable(1)
        var dice = Dice(1)
        var project = Project(id: ids.make(), title: "A Long Book", author: "A. Writer")
        for chapter in 1...40 {
            let id = try project.addSection(role: .chapter, title: ExactString("Chapter \(chapter)"), ids: &ids)
            let scenes = (0..<3).map { _ in
                ProjectScene(id: ids.make(), blocks: (0..<20).map { _ in
                    let sentence = (0..<50).map { _ in dice.pick(words) }.joined(separator: " ")
                    return TextBlock(header: BlockHeader(id: ids.make()), inlines: [
                        .text(ExactString(sentence + " "), .none), .text("indeed", Marks(styles: [.emphasis])), .text(".", .none),
                    ])
                })
            }
            try project.setSection(ProjectSection(header: project.sections[id]!.header, scenes: scenes))
        }
        return project
    }

    @Test("goes out and comes in")
    func roundTrip() throws {
        let project = try Self.book()
        let count = project.inOrder.reduce(0) { $0 + $1.plainText.split(whereSeparator: \.isWhitespace).count }
        #expect(count >= 120_000)
        let file = try Self.measured("Export") { try WordExport.make(from: project, options: .init(page: .a4)) { _ in Data() } }
        let result = try Self.measured("Import") {
            let manuscript = try WordManuscript.read(file.data)
            var ids = IdentityMaker.repeatable(2)
            return try manuscript.makeProject(manuscript.structure(), ids: &ids)
        }
        #expect(result.project.inOrder.map(\.plainText) == project.inOrder.map(\.plainText))
        print("MEASURED file of \(file.data.count / 1024) KB")
    }

    @Test("comes in when Word has cut it into single words")
    func busyFile() throws {
        var dice = Dice(2)
        var body = ""
        for chapter in 1...40 {
            body += p("Chapter \(chapter)", style: "Heading1")
            for _ in 0..<60 {
                body += "<w:p w:rsidR=\"00A1\" w:rsidRDefault=\"00B2\">" + (0..<50).map { _ in
                    "<w:proofErr w:type=\"spellStart\"/>" + r(dice.pick(Self.words) + " ", "<w:rFonts w:ascii=\"Garamond\" w:hAnsi=\"Garamond\"/><w:sz w:val=\"24\"/><w:lang w:val=\"en-GB\"/>") + "<w:proofErr w:type=\"spellEnd\"/>"
                }.joined() + "</w:p>"
            }
        }
        let data = try HandMadeFile(body).data()
        let result = try Self.measured("Import, every word marked separately (\(body.utf8.count / 1_048_576) MB of XML)") {
            let manuscript = try WordManuscript.read(data)
            var ids = IdentityMaker.repeatable(2)
            return try manuscript.makeProject(manuscript.structure(), ids: &ids)
        }
        #expect(result.project.sections.count == 40)
        #expect(result.project.sections.values.allSatisfy { $0.scenes.first?.blocks.count == 60 && $0.blocks.allSatisfy { $0.inlines.count == 1 } })
    }
}
