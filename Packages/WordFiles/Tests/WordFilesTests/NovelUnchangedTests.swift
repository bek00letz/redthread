import Foundation
import ProjectModel
import Testing
@testable import WordFiles

/// The Word file of everything that is no script, as it was before scripts had capitals and brackets in theirs.
@Suite struct NovelFileUnchangedTests {
    static func fingerprint() throws -> (sum: String, projects: Int) {
        var sum: UInt64 = 0xCBF2_9CE4_8422_2325, projects = 0
        for seed in 7000..<7080 {
            var maker = RandomProject(seed: UInt64(seed))
            let project = try maker.make(), pictures = maker.pictures
            if [FormID.screenplay, .stagePlay].contains(project.form) { continue }
            projects += 1
            let file = try ZipReader(WordExport.make(from: project, options: .init(page: .a4)) { pictures[$0]! }.data, limits: .standard)
            for name in ["word/document.xml", "word/footnotes.xml", "word/styles.xml"] {
                for byte in try file.read(name, limit: 1 << 24) ?? Data() { sum = (sum ^ UInt64(byte)) &* 0x100_0000_01B3 }
            }
        }
        return (String(sum, radix: 16), projects)
    }

    @Test func theFileIsTheSame() throws {
        let made = try Self.fingerprint()
        #expect(made.projects > 40)
        #expect(made.sum == "7107cb922d0b8b72")
    }
}
