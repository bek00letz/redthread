import CryptoKit
import Foundation
import ProjectModel

public struct FormatVersion: Hashable, Sendable, Comparable {
    public var major: Int
    public var minor: Int

    public init(major: Int, minor: Int) {
        self.major = major
        self.minor = minor
    }

    /// The newest one this version knows. See docs/FORMAT.md for what each number means.
    public static let current = FormatVersion(major: 1, minor: 3)

    /// What a file is that has none of what came later. It is written as this, so an older program gets exactly what it
    /// always got.
    static let withoutNews = FormatVersion(major: 1, minor: 2)

    /// The oldest one that describes this project, kept in files with these names. The files can be more than the project
    /// knows of, such as a board that can't be read.
    static func needed(for project: Project, in paths: some Sequence<String>) -> FormatVersion {
        project.pages != nil || paths.contains(PartPath.board) ? .current : .withoutNews
    }

    public static func < (left: FormatVersion, right: FormatVersion) -> Bool {
        (left.major, left.minor) < (right.major, right.minor)
    }
}

/// Names inside the package.
package enum PartPath {
    package static let manifest = "manifest.json"
    package static let project = "project.json"
    package static let story = "story.json"
    package static let decisions = "decisions.json"
    package static let board = "board.json"
    package static let sections = "sections/"
    package static let history = "history/"
    package static let assets = "assets/"
    package static let versions = "versions/"
    package static let versionParts = "versions/parts/"
    package static let setAside = "damaged/"

    package static func section(_ id: SectionID) -> String { "\(sections)\(id).json" }
    package static func asset(_ name: AssetName) -> String { "\(assets)\(name)" }
    package static func version(_ id: VersionID) -> String { "\(versions)\(id).json" }

    package static func section(from path: String) -> SectionID? {
        guard path.hasPrefix(sections), path.hasSuffix(".json"),
              let id = SectionID(String(path.dropFirst(sections.count).dropLast(5))),
              section(id) == path
        else { return nil }
        return id
    }

    package static func history(_ year: Int) -> String {
        let digits = String(year)
        return "\(history)\(String(repeating: "0", count: max(0, 4 - digits.count)))\(digits).json"
    }

    package static func historyYear(from path: String) -> Int? {
        guard path.hasPrefix(history), path.hasSuffix(".json"),
              let year = Int(path.dropFirst(history.count).dropLast(5)), year > 0, history(year) == path
        else { return nil }
        return year
    }

    package static func assetName(from path: String) -> AssetName? {
        path.hasPrefix(assets) ? AssetName(String(path.dropFirst(assets.count))) : nil
    }
}

package func sha256(_ data: Data) -> String {
    SHA256.hash(data: data).map { byte in
        let digits = String(byte, radix: 16)
        return digits.count == 1 ? "0" + digits : digits
    }.joined()
}

extension AssetName {
    /// The name for a picture's bytes. The same picture always gets the same name.
    public init?(data: Data, fileExtension: String) {
        self.init("\(sha256(data)).\(fileExtension.lowercased())")
    }
}

/// The project as separate files, and back. Used by saving, versions and the crash journal alike,
/// so there is only one way a project is ever written down.
package enum ProjectParts {
    package static func encode(_ project: Project) -> [String: JSON] {
        var parts: [String: JSON] = [
            PartPath.project: projectPart(project),
            PartPath.story: storyPart(project),
            PartPath.decisions: decisionsPart(project),
        ]
        WholeBook.onRead?()
        for section in project.sections.values { parts[PartPath.section(section.id)] = section.json }
        parts[PartPath.board] = project.board?.json
        return parts
    }

    package static func projectPart(_ project: Project) -> JSON {
        var fields = FieldWriter()
        fields.set("id", project.id)
        fields.set("title", text: project.title)
        fields.set("author", text: project.author)
        fields.set("language", name: project.language)
        fields.set("form", name: project.form)
        fields.set("wordTarget", project.wordTarget.map(JSON.integer))
        fields.set("dayTarget", project.dayTarget.map(JSON.integer))
        fields.set("outline", project.outline.json)
        fields.set("worlds", project.worlds)
        fields.set("kinds", project.kinds)
        fields.set("findingRules", project.findingRules)
        // Written even when empty: no list means a file from before labels, which gets the starting ones.
        fields.set("labels", .array(project.labels.map(\.json)))
        // What came later stands last, in the order it came. An older program writes what it doesn't know there too, so the
        // file stays the same whoever saves it.
        fields.set("pages", project.pages?.json)
        fields.set(Project.formerFormKey, project.formerForm?.json)
        return fields.finish(project.extras)
    }

    package static func storyPart(_ project: Project) -> JSON {
        var fields = FieldWriter()
        fields.set("items", project.items)
        return fields.finish(project.storyExtras)
    }

    package static func decisionsPart(_ project: Project) -> JSON {
        var fields = FieldWriter()
        fields.set("kindAssignments", project.kindAssignments)
        fields.set("decisions", project.decisions)
        return fields.finish(project.decisionsExtras)
    }

    /// Reads whatever can be read. Each part that cannot is reported and leaves a gap, not a failure.
    /// - Parameter standIns: the parts that only stand in for one that is on its way. What such a section shares with the
    ///   others keeps its identity there.
    package static func decode(
        _ parts: [String: Result<JSON, any Error>], fallbackID: ProjectID, standIns: Set<String> = []
    ) -> (project: Project, notices: [Notice]) {
        var notices: [Notice] = []

        func read<Value>(_ path: String, _ body: (JSON) throws -> Value) -> Value? {
            guard let part = parts[path] else {
                notices.append(Notice(.missing, path))
                return nil
            }
            do {
                return try body(part.get())
            } catch {
                notices.append(Notice(.damaged, path, detail: String(describing: error)))
                return nil
            }
        }

        var project = read(PartPath.project) { json -> Project in
            var fields = try FieldReader(json, place: "project")
            var project = Project(id: try fields.requiredIdentity("id"))
            project.title = try fields.text("title") ?? ""
            project.author = try fields.text("author") ?? ""
            project.language = try fields.name("language") ?? "en"
            project.form = try fields.name("form") ?? .novel
            project.wordTarget = try fields.integer("wordTarget")
            project.dayTarget = try fields.integer("dayTarget")
            project.pages = fields.value("pages").map(PagePlan.init(json:))
            if let outline = fields.value("outline") {
                project.outline = try Outline(json: outline, place: "project.outline")
            }
            let worlds: [World] = try fields.list("worlds")
            let kinds: [CardKind] = try fields.list("kinds")
            let rules: [FindingRule] = try fields.list("findingRules")
            if !worlds.isEmpty { project.worlds = worlds }
            if !kinds.isEmpty {
                project.kinds = kinds
                project.findingRules = rules
            }
            if fields.rest["labels"] != nil { project.labels = try fields.list("labels") }
            project.extras = fields.rest
            // It never makes the project a damaged part. What can't be read stays where it is.
            if let former = fields.value(Project.formerFormKey).flatMap({ try? FormerForm(json: $0, place: "project.formerForm") }) {
                project.formerForm = former
                project.extras = fields.rest
            }
            return project
        } ?? Project(id: fallbackID)

        var yielding: [ProjectSection] = []
        for path in parts.keys.sorted() {
            guard let id = PartPath.section(from: path) else { continue }
            let section = read(path) { json -> ProjectSection in
                let section = try ProjectSection(json: json, place: path)
                guard section.id == id else {
                    throw FormatError(place: path, reason: "holds a different section than its name says")
                }
                return section
            }
            if standIns.contains(path) { section.map { yielding.append($0) } } else if let section { project.sections[id] = section }
        }

        let story = read(PartPath.story) { json -> ([StoryItem], JSONObject) in
            var fields = try FieldReader(json, place: "story")
            return (try fields.list("items"), fields.rest)
        }
        if let story { (project.items, project.storyExtras) = story }

        let decided = read(PartPath.decisions) { json -> ([KindAssignment], [Decision], JSONObject) in
            var fields = try FieldReader(json, place: "decisions")
            return (try fields.list("kindAssignments"), try fields.list("decisions"), fields.rest)
        }
        if let decided { (project.kindAssignments, project.decisions, project.decisionsExtras) = decided }

        // Most books have none, which is nothing to report. If the list of files names one, whoever has the list does.
        if parts[PartPath.board] != nil { project.board = read(PartPath.board) { try Pinboard(json: $0, place: "board") } }

        notices += repair(&project, present: Set(parts.keys))
        for section in yielding { project.standIn(section) }
        return (project, notices)
    }

    /// The writing history, one file a year. A project nobody has written in has none, so a year that is
    /// not there is nothing to report.
    package static func encode(_ writing: WritingHistory) -> [String: JSON] {
        Dictionary(uniqueKeysWithValues: writing.years.map { (PartPath.history($0.key), $0.value.json) })
    }

    package static func decodeWriting(
        _ parts: [String: Result<JSON, any Error>]
    ) -> (writing: WritingHistory, notices: [Notice]) {
        var writing = WritingHistory(), notices: [Notice] = []
        for path in parts.keys.sorted() {
            guard let year = PartPath.historyYear(from: path), let part = parts[path] else { continue }
            do {
                writing.years[year] = try WritingHistory.Year(json: part.get(), year: year, place: path)
            } catch {
                notices.append(Notice(.damaged, path, detail: String(describing: error)))
            }
        }
        return (writing, notices)
    }

    /// Whether a file is one this version reads into the project. Everything else is only carried along.
    package static func isPart(_ path: String) -> Bool {
        path == PartPath.project || path == PartPath.story || path == PartPath.decisions || path == PartPath.board
            || PartPath.section(from: path) != nil || PartPath.historyYear(from: path) != nil
    }

    /// Puts right what separate files can disagree about, for example after a sync service delivered
    /// only some of them. Nothing is dropped; everything done is reported.
    private static func repair(_ project: inout Project, present: Set<String>) -> [Notice] {
        var notices: [Notice] = []

        var listed: Set<SectionID> = []
        func withoutRepeats(_ nodes: [OutlineNode]) -> [OutlineNode] {
            nodes.flatMap { node -> [OutlineNode] in
                let isNew = listed.insert(node.section).inserted
                let children = withoutRepeats(node.children)
                if isNew { return [OutlineNode(node.section, children: children, extras: node.extras)] }
                notices.append(Notice(.listedTwice, PartPath.section(node.section)))
                return children
            }
        }
        for zone in OutlineZone.allCases { project.outline[zone] = withoutRepeats(project.outline[zone]) }

        for id in listed.sorted(by: { $0.description < $1.description })
        where project.sections[id] == nil && !present.contains(PartPath.section(id)) {
            notices.append(Notice(.missing, PartPath.section(id)))
        }
        // Text the outline does not mention is shown to the author, not hidden from them.
        for id in project.sections.keys.sorted(by: { $0.description < $1.description }) where !listed.contains(id) {
            project.outline[.unplaced].append(OutlineNode(id))
            notices.append(Notice(.notInOutline, PartPath.section(id)))
        }

        notices += replaceRepeatedIdentities(&project)
        notices += nameWhatIsMissing(&project)
        var assigned: Set<Subject> = []
        project.kindAssignments.removeAll { assignment in
            if assigned.insert(assignment.subject).inserted { return false }
            notices.append(Notice(.assignedTwice, PartPath.decisions, detail: "\(assignment.subject)"))
            return true
        }
        for item in project.items where project.hasContainerLoop(item.id) {
            if let index = project.items.firstIndex(where: { $0.id == item.id }) { project.items[index].within = nil }
            notices.append(Notice(.containsItself, PartPath.story, detail: item.id.description))
        }
        return notices
    }

    /// Worlds and kinds that a part mentions and the project does not have.
    fileprivate static func nameWhatIsMissing(_ project: inout Project) -> [Notice] {
        var notices: [Notice] = []
        let worlds = Set(project.worlds.map(\.id))
        var lost: [WorldID] = project.outline.all.compactMap { project.sections[$0]?.header.world }
        lost += project.items.map(\.world)
        for world in lost where !worlds.contains(world) && !project.worlds.contains(where: { $0.id == world }) {
            project.worlds.append(World(id: world))
            notices.append(Notice(.missingWorld, PartPath.project, detail: world.description))
        }
        let kinds = project.kindAssignments.map(\.kind) + project.findingRules.map(\.kind)
        for kind in kinds where project.kind(kind) == nil {
            project.kinds.append(CardKind(id: kind, name: "", icon: "", color: .unknown(.null)))
            notices.append(Notice(.missingKind, PartPath.project, detail: kind.description))
        }
        return notices
    }

    /// Two copies of one identity, in reading order: the first keeps it.
    fileprivate static func replaceRepeatedIdentities(_ project: inout Project) -> [Notice] {
        let all = project.collectIdentities()
        guard Set(all).count != all.count else { return [] }
        var notices: [Notice] = []
        // Seeded by the project, so opening the same file twice repairs it the same way.
        var ids = IdentityMaker(RepeatableGenerator(seed: project.id.uuid))
        separateRecords(&project, &ids)
        var claims = IdentityClaims(used: Set(project.outline.all.map(\.uuid)))
        claims.used.formUnion([project.id.uuid])
        for id in project.outline.all {
            guard let section = project.sections[id] else { continue }
            claims.used.remove(id.uuid)
            let repaired = section.claimed(&claims, &ids)
            if repaired != section {
                notices.append(Notice(.repeatedIdentity, PartPath.section(id)))
                project.sections[id] = repaired
            }
        }
        func unique<Subject>(_ id: Identity<Subject>, _ path: String) -> Identity<Subject> {
            let kept = claims.keepOrReplace(id, &ids)
            if kept != id { notices.append(Notice(.repeatedIdentity, path, detail: id.description)) }
            return kept
        }
        for index in project.worlds.indices {
            project.worlds[index].id = unique(project.worlds[index].id, PartPath.project)
        }
        for index in project.kinds.indices {
            project.kinds[index].id = unique(project.kinds[index].id, PartPath.project)
            project.kinds[index].replaces.removeAll { !claims.claimIfFree($0.uuid) }
        }
        for index in project.labels.indices {
            project.labels[index].id = unique(project.labels[index].id, PartPath.project)
        }
        func repairItem(_ item: inout StoryItem) {
            item.id = unique(item.id, PartPath.story)
            for index in item.absorbed.indices { repairItem(&item.absorbed[index]) }
        }
        for index in project.items.indices { repairItem(&project.items[index]) }
        for index in project.decisions.indices {
            project.decisions[index].id = unique(project.decisions[index].id, PartPath.decisions)
        }
        if let (board, replaced) = project.board?.claimed(&claims, &ids) {
            project.board = board
            notices += replaced.map { Notice(.repeatedIdentity, PartPath.board, detail: $0.uuidString.lowercased()) }
        }
        return notices
    }
}

extension Project {
    /// Adds a section that was part of the book all along and could not be read until now. It goes where the outline
    /// has it, or else under Not placed. One that is here already stays as it is, unless it is the one it replaces.
    package mutating func takeIn(_ section: ProjectSection, insteadOf standIn: ProjectSection? = nil) {
        guard sections[section.id] == standIn else { return }
        sections[section.id] = section
        if !outline.all.contains(section.id) { outline[.unplaced].append(OutlineNode(section.id)) }
        _ = ProjectParts.replaceRepeatedIdentities(&self)
        _ = ProjectParts.nameWhatIsMissing(&self)
    }

    /// Shows a section as it was, because the one that belongs here can't be read yet. Words can have moved between
    /// chapters since, so whatever it shares with the others keeps its identity there and gets a new one here.
    package mutating func standIn(_ section: ProjectSection) {
        guard sections[section.id] == nil else { return }
        var ids = IdentityMaker(RepeatableGenerator(seed: id.uuid))
        let used = Set(collectIdentities()).subtracting([section.id.uuid])
        takeIn(ProjectParts.yielding(section, to: used, &ids))
    }
}

extension ProjectParts {
    /// The section with new identities for all that are used elsewhere. Nothing in it is dropped.
    fileprivate static func yielding(
        _ section: ProjectSection, to used: Set<UUID>, _ ids: inout IdentityMaker
    ) -> ProjectSection {
        if used.isDisjoint(with: section.identities) { return section }
        var claims = IdentityClaims(used: used)
        var copy = withoutRecords(section).claimed(&claims, &ids)
        copy.header.absorbedScenes = section.header.absorbedScenes
        copy.header.absorbedSections = section.header.absorbedSections
        for index in copy.header.absorbedScenes.indices {
            copy.header.absorbedScenes[index].id = claims.keepOrReplace(copy.header.absorbedScenes[index].id, &ids)
        }
        for index in copy.header.absorbedSections.indices {
            copy.header.absorbedSections[index].id = claims.keepOrReplace(copy.header.absorbedSections[index].id, &ids)
        }
        var scenes = copy.scenes
        for (index, scene) in section.scenes.enumerated() {
            scenes[index].header.absorbed = scene.header.absorbed
            for record in scenes[index].header.absorbed.indices {
                scenes[index].header.absorbed[record].id = claims.keepOrReplace(scenes[index].header.absorbed[record].id, &ids)
            }
        }
        copy.setContent(opening: copy.opening, scenes: scenes)
        return copy
    }

    /// Without the scenes and sections that were joined to it.
    private static func withoutRecords(_ section: ProjectSection) -> ProjectSection {
        var bare = section
        bare.header.absorbedScenes = []
        bare.header.absorbedSections = []
        bare.setContent(opening: section.opening, scenes: section.scenes.map { scene in
            ProjectScene(header: SceneHeader(record: scene.header.record), blocks: scene.blocks)
        })
        return bare
    }

    /// A scene can be both present and recorded as joined, if files from two different saves were mixed.
    /// The present one keeps the identity. The record keeps its title and note under a new one.
    private static func separateRecords(_ project: inout Project, _ ids: inout IdentityMaker) {
        var used: Set<UUID> = []
        for section in project.sections.values { used.formUnion(withoutRecords(section).identities) }
        var claims = IdentityClaims(used: used)
        for id in project.outline.all {
            guard var section = project.sections[id] else { continue }
            for index in section.header.absorbedScenes.indices {
                section.header.absorbedScenes[index].id =
                    claims.keepOrReplace(section.header.absorbedScenes[index].id, &ids)
            }
            for index in section.header.absorbedSections.indices {
                section.header.absorbedSections[index].id =
                    claims.keepOrReplace(section.header.absorbedSections[index].id, &ids)
            }
            var scenes = section.scenes
            for index in scenes.indices {
                for record in scenes[index].header.absorbed.indices {
                    scenes[index].header.absorbed[record].id =
                        claims.keepOrReplace(scenes[index].header.absorbed[record].id, &ids)
                }
            }
            section.setContent(opening: section.opening, scenes: scenes)
            project.sections[id] = section
        }
    }
}

/// Something the author should be told about after opening. Nothing it describes has been thrown away.
public struct Notice: Hashable, Sendable, CustomStringConvertible {
    public enum Kind: String, Hashable, Sendable {
        /// Listed by the project but not in the package.
        case missing
        /// There, but unreadable. Its bytes are kept.
        case damaged
        /// Listed by the project and not readable yet. What was open here stands in for it.
        case stillOnItsWay
        /// Readable, but not the one the list of files announces, which this Mac has never read. It may still be on its way.
        case notAsListed
        /// Readable, but not what was last saved: something else changed it since.
        case changedOutside
        /// Text no outline mentions. It was put under Not placed.
        case notInOutline
        case listedTwice
        case repeatedIdentity
        case missingWorld
        case missingKind
        case assignedTwice
        case containsItself
        /// An unreadable file set aside by an earlier save.
        case setAside
    }

    public let kind: Kind
    public let path: String
    public let detail: String

    package init(_ kind: Kind, _ path: String, detail: String = "") {
        self.kind = kind
        self.path = path
        self.detail = detail
    }

    public var description: String { detail.isEmpty ? "\(kind) \(path)" : "\(kind) \(path): \(detail)" }
}

/// A small repeatable generator, for repairs that must come out the same every time.
package struct RepeatableGenerator: RandomNumberGenerator, Sendable {
    private var state: UInt64

    package init(seed: UInt64) {
        state = seed
    }

    package init(seed: UUID) {
        state = withUnsafeBytes(of: seed.uuid) { bytes in
            bytes.reduce(0xCBF2_9CE4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
        }
    }

    package mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
