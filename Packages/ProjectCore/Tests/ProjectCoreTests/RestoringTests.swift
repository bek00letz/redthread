import Foundation
@testable import ProjectFile
@testable import ProjectModel
import Testing

/// Random projects are written, kept, changed and brought back. The seed is in every message, so a run can be replayed.
@Suite("Bringing back what was")
struct RestoringTests {
    /// What a section says, without the identities a restored copy may have had to change.
    private func words(_ section: ProjectSection?) -> [String] {
        guard let section else { return [] }
        return [section.title.string, section.header.note.string] + section.opening.map(\.plainText)
            + section.scenes.flatMap { ["—", $0.title.string, $0.note.string] + $0.blocks.map(\.plainText) }
    }

    /// The label a section and each of its scenes shows.
    private func labels(_ id: SectionID, in project: Project) -> [SceneLabel?] {
        guard let section = project.sections[id] else { return [] }
        return [project.label(of: Subject(form: .section, uuid: id.uuid))]
            + section.scenes.map { project.label(of: Subject(form: .scene, uuid: $0.id.uuid)) }
    }

    @Test("The whole project comes back exactly, and so does any one section, whatever happened since", arguments: 0..<8)
    func random(_ batch: UInt64) throws {
        for seed in (batch * 40)..<(batch * 40 + 40) {
            var session = try RandomSession(seed: seed)
            for _ in 0..<25 { try session.advance() }
            var package = ProjectPackage(project: session.project)
            let version = package.keepVersion(named: "Kept", at: Date(timeIntervalSince1970: 1_900_000_000), ids: &session.ids)
            for _ in 0..<25 { try session.advance() }
            let now = session.project
            let (old, notices) = package.project(in: version)
            #expect(notices.isEmpty, "seed \(seed)")

            var whole = now
            whole.goBack(to: old)
            #expect(whole.problems() == [], "seed \(seed)")
            let given = whole.decisions.filter { one in !old.decisions.contains { $0.id == one.id } }
            #expect(given.allSatisfy { $0.passages.allSatisfy(whole.stillReads) }, "seed \(seed)")
            var twice = whole
            twice.goBack(to: old)
            #expect(twice == whole, "seed \(seed)")
            // Everything but the answers is exactly as it was, and so are they if none was given or taken back since.
            var silent = old
            silent.goBack(to: old)
            #expect(silent == old, "seed \(seed)")
            whole.decisions = old.decisions
            // From before the first pin, it says nothing about the board.
            if old.board == nil {
                #expect(whole.board == now.board, "seed \(seed)")
                whole.board = nil
            }
            #expect(whole == old, "seed \(seed)")

            for id in old.outline.all {
                var one = now
                let restored = try one.restoreSection(id, from: old, ids: &session.ids)
                #expect(one.problems() == [], "seed \(seed), section \(id)")
                #expect(words(one.sections[restored]) == words(old.sections[id]), "seed \(seed), section \(id)")
                // A label is called what it is called now. One that is gone is back as it was.
                let known = Dictionary(uniqueKeysWithValues: now.labels.map { ($0.id, $0.name) })
                #expect(labels(restored, in: one).map(\.?.name) == labels(id, in: old).map { $0.map { known[$0.id] ?? $0.name } }, "seed \(seed)")
                #expect(one.labels.filter(now.labels.contains) == now.labels, "seed \(seed)")
                #expect(one.sections[restored]?.header.wordTarget == old.sections[id]?.header.wordTarget, "seed \(seed)")
                // Nothing else changed: neither the words nor the order of any other section.
                #expect(one.sections.filter { $0.key != restored } == now.sections.filter { $0.key != restored }, "seed \(seed)")
                #expect(one.outline.all.filter { $0 != restored } == now.outline.all.filter { $0 != restored }, "seed \(seed)")
                #expect(one.items == now.items && one.decisions.map(\.id) == now.decisions.map(\.id), "seed \(seed)")
            }
        }
    }

    @Test("Going back keeps what the author said since about words that are there again")
    func answersSince() throws {
        var ids = IdentityMaker.repeatable(8), project = Project(id: ids.make())
        let chapter = try project.addSection(role: .chapter, ids: &ids), world = project.worlds[0].id
        try project.type("Mara had red hair. Tom sang.", replacing: 0..<0, in: chapter, ids: &ids)
        func passage(_ words: String) -> Passage {
            let block = project.sections[chapter]!.blocks[0]
            return project.passage(in: block.id, block.plainText.onlyPlace(of: words)!)!
        }
        let replaced = project.addDecision(.sameThing, names: ["Mara", "Tom"], in: world, ids: &ids)
        let takenBack = project.addDecision(.misread, passages: [passage("sang")], ids: &ids)
        let kept = project.addDecision(.misread, passages: [passage("red hair")], ids: &ids)
        let lost = project.addDecision(.isA, answer: "person", names: ["Tom"], in: world, ids: &ids)
        let old = project

        project.removeDecision(replaced)
        project.removeDecision(takenBack)
        let answer = project.addDecision(.differentThings, names: ["Mara", "Tom"], in: world, ids: &ids)
        try project.type("Once ", replacing: 0..<0, in: chapter, ids: &ids)
        let moved = project.addDecision(.notAbout, passages: [passage("sang")], ids: &ids)
        try project.type("Ida came. ", replacing: 0..<0, in: chapter, ids: &ids)
        project.addDecision(.misread, passages: [passage("Ida came")], ids: &ids)
        project.addDecision(.isA, answer: "person", names: ["Ida"], in: world, ids: &ids)
        // With Tom gone, the author takes back an answer that has nothing to be about.
        let end = passage("Tom sang.").range
        try project.type("", replacing: end, in: chapter, ids: &ids)
        project.removeDecision(lost)

        project.goBack(to: old)
        #expect(project.decisions.map(\.id) == [replaced, takenBack, kept, lost, answer, moved])
        #expect(project.decisions.flatMap(\.passages).allSatisfy(project.stillReads))
    }

    @Test("Going back does not bring back what the author replaced or took back while the words were there")
    func answersTakenBack() throws {
        var ids = IdentityMaker.repeatable(9), project = Project(id: ids.make())
        let chapter = try project.addSection(role: .chapter, ids: &ids), world = project.worlds[0].id
        try project.type("Mara met Tom.", replacing: 0..<0, in: chapter, ids: &ids)
        let replaced = project.addDecision(.sameThing, names: ["Mara", "Tom"], in: world, ids: &ids)
        let block = project.sections[chapter]!.blocks[0].id
        let takenBack = project.addDecision(.misread, passages: [project.passage(in: block, 0..<4)!], ids: &ids)
        let old = project
        project.removeDecision(replaced)
        project.removeDecision(takenBack)
        let answer = project.addDecision(.differentThings, names: ["Mara", "Tom"], in: world, ids: &ids)
        try project.type("Again ", replacing: 0..<0, in: chapter, ids: &ids)
        project.goBack(to: old)
        #expect(project.decisions.map(\.id) == [answer] && project.sections == old.sections)
    }

    @Test("What the author said of somebody stays, however the book writes their name", arguments: [
        ("MARA\nNo.\nTOM HALE\nYes.", "Tom Hale"), ("Dr. Mara Hale met TOM.", "Dr Mara Hale"), ("Mara and Tom Hale came.", "Mara Hale"), ("ÉLODIE met Mara and Tom.", "Elodie"), ("GROSS met Mara.", "Groß"),
        ("マラさんが来た。", "マラ"),
    ])
    func namesAsWritten(_ text: String, _ name: String) throws {
        var ids = IdentityMaker.repeatable(10), project = Project(id: ids.make())
        let chapter = try project.addSection(role: .chapter, ids: &ids), world = project.worlds[0].id
        try project.type(text, replacing: 0..<0, in: chapter, ids: &ids)
        let old = project
        project.addDecision(.isA, answer: "person", names: [ExactString(name)], in: world, ids: &ids)
        project.addDecision(.isA, answer: "person", names: ["Ida"], in: world, ids: &ids)
        try project.type("Later. ", replacing: 0..<0, in: chapter, ids: &ids)
        let before = project
        project.goBack(to: old)
        #expect(project.decisions == [before.decisions[0]])
        // And there again, with nothing lost that was said since.
        project.goBack(to: before)
        #expect(project.decisions.first == before.decisions[0])
    }

    @Test("A state that went on apart from this one brings all its answers, for nobody took them back", arguments: [false, true])
    func apart(_ isApart: Bool) throws {
        var ids = IdentityMaker.repeatable(11), project = Project(id: ids.make())
        let chapter = try project.addSection(role: .chapter, ids: &ids), world = project.worlds[0].id
        try project.type("Mara met Tom.", replacing: 0..<0, in: chapter, ids: &ids)
        let both = project.addDecision(.isA, answer: "person", names: ["Mara"], in: world, ids: &ids)
        var mine = project
        let ours = mine.addDecision(.isA, answer: "person", names: ["Tom"], in: world, ids: &ids)
        mine.addDecision(.died, names: ["Mara"], in: world, ids: &ids)
        let theirs = project.addDecision(.sameThing, names: ["Mara", "Tom"], in: world, ids: &ids)
        // Both said this, each for themselves.
        project.addDecision(.died, names: ["Mara"], in: world, ids: &ids)
        var package = ProjectPackage(project: project)
        let version = package.keepVersion(of: mine, named: "Mine", reason: isApart ? .replaced : .author, at: Date(timeIntervalSince1970: 1_900_000_000), ids: &ids)
        project.goBack(to: package.project(in: version).project, asIn: version)
        if isApart {
            #expect(project.decisions.first?.id == theirs && Array(project.decisions.dropFirst()) == mine.decisions)
        } else {
            #expect(project.decisions.contains { $0.id == both } && !project.decisions.contains { $0.id == ours })
        }
    }

    @Test("A label that was removed comes back with its chapter, unless there is one with its name by now")
    func removedLabels() throws {
        var ids = IdentityMaker.repeatable(6)
        var project = Project(id: ids.make())
        let chapter = try project.addSection(role: .chapter, ids: &ids), other = try project.addSection(role: .chapter, ids: &ids)
        let scene = Subject(form: .scene, uuid: project.sections[chapter]!.scenes[0].id.uuid)
        let whole = Subject(form: .section, uuid: chapter.uuid)
        let salt = project.addLabel(name: "Salt", color: .palette("sky"), at: 1, ids: &ids)
        let tide = project.addLabel(name: "Tide", color: .palette("butter"), ids: &ids)
        try project.setLabel(salt, of: scene)
        try project.setLabel(tide, of: whole)
        let old = project

        try project.removeLabel(salt)
        try project.removeLabel(tide)
        #expect(project.label(of: scene) == nil)
        let new = project.addLabel(name: "Tide", color: .palette("mint"), ids: &ids)
        let before = project
        try project.restoreSection(chapter, from: old, ids: &ids)
        #expect(project.label(of: scene) == old.labels[1], "Back with its name and colour")
        #expect(project.labels.map(\.id) == [old.labels[0].id, salt, old.labels[2].id, new], "Back in its place")
        #expect(project.label(of: whole)?.id == new && project.label(of: whole)?.color == .palette("mint"))
        #expect(project.problems() == [])

        // A section without labels brings none.
        project = before
        try project.restoreSection(other, from: old, ids: &ids)
        #expect(project.labels == before.labels)
    }

    @Test("A deleted chapter returns between its old neighbours, and a scene that moved away stays where it is")
    func places() throws {
        var ids = IdentityMaker.repeatable(5)
        var project = Project(id: ids.make())
        let part = try project.addSection(role: .part, title: "One", ids: &ids)
        let chapters = try (0..<3).map { number in
            let id = try project.addSection(role: .chapter, inside: part, ids: &ids)
            try project.type("Chapter \(number).", replacing: 0..<0, in: id, ids: &ids)
            return id
        }
        let old = project
        let scene = project.sections[chapters[1]]!.scenes[0].id
        try project.moveScene(scene, to: chapters[0], at: 1, ids: &ids)
        try project.deleteSection(chapters[1])

        #expect(try project.restoreSection(chapters[1], from: old, ids: &ids) == chapters[1])
        #expect(project.outline[.body][0].children.map(\.section) == chapters)
        #expect(project.sections[chapters[1]]?.plainText == "Chapter 1.\n")
        #expect(project.sections[chapters[0]]?.scenes.map(\.id).contains(scene) == true)
        #expect(project.problems() == [])

        // The part is gone as well: it goes where the part was.
        project = old
        for id in [part, chapters[2]] { try project.deleteSection(id) }
        try project.restoreSection(chapters[2], from: old, ids: &ids)
        #expect(Set(project.outline[.body].map(\.section)) == Set(chapters))
        #expect(project.problems() == [])
    }
}

@Suite("Looking at a project without opening it")
struct GlanceTests {
    let folder: TemporaryFolder
    let file: URL

    init() throws {
        folder = try TemporaryFolder()
        file = folder.file("Novel")
        var package = ProjectPackage(project: try Samples.novella())
        try package.save(to: file)
    }

    @Test("Sees the project, and nothing on the drive changes, not even around a save that was cut short")
    func looks() throws {
        // What a save leaves on a drive that cannot exchange two folders. Opening would tidy this up.
        try FileManager.default.copyItem(at: file, to: folder.file(".Novel.previous-1"))
        let before = try Self.everything(in: folder.url)
        let glance = try #require(try ProjectGlance.look(at: file))
        #expect(glance.project == (try Samples.novella()))
        #expect(glance.access == .editable)
        #expect(glance.unreadable == [])
        #expect(try ProjectGlance.look(at: file, unless: glance.stamp) == nil)
        #expect(try Self.everything(in: folder.url) == before)
    }

    @Test("A file that is only in iCloud is never read")
    func elsewhere() throws {
        var reads = 0
        #expect(throws: ProjectGlance.Failure.notDownloaded) {
            _ = try ProjectGlance.look(at: file, unless: nil, reading: { reads += 1 }) { $0.st_mode & S_IFMT == S_IFREG }
        }
        #expect(reads == 0)
    }

    @Test("A file that is saved while it is read is read again, so old and new are never mixed")
    func changing() throws {
        var package = try ProjectPackage.open(file), saves = 0
        let glance = try ProjectGlance.look(at: file, unless: nil, reading: {
            guard saves < 2 else { return }
            saves += 1
            package.project.title = ExactString("Title \(saves)")
            #expect(throws: Never.self) { try package.save() }
        }, isElsewhere: { _ in false })
        #expect(glance?.project == package.project)
        #expect(throws: ProjectGlance.Failure.keepsChanging) {
            _ = try ProjectGlance.look(at: file, unless: nil, reading: {
                package.project.title = "Again"
                try? package.save()
            }, isElsewhere: { _ in false })
        }
        try FileManager.default.removeItem(at: file)
        #expect(throws: ProjectGlance.Failure.nothingThere) { _ = try ProjectGlance.look(at: file) }
    }

    private static func everything(in folder: URL) throws -> [String: Data?] {
        var found: [String: Data?] = [:]
        for path in try FileManager.default.subpathsOfDirectory(atPath: folder.path) {
            found.updateValue(try? Data(contentsOf: folder.appending(path: path)), forKey: path)
        }
        return found
    }
}
