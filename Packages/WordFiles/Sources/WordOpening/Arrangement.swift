import Foundation
import ProjectFile
import ProjectModel
import ProjectSession
import WordFiles

/// Looking a book over: its chapters and scenes on a copy, to rename, join, split, move or leave out.
///
/// The same before the book exists and after the author has written in it. Every change is one of the project's own,
/// made on the text as it is now, so whatever was written since simply goes along. Nothing outside the copy changes
/// until somebody takes `project` over.
@MainActor
public final class Arrangement {
    public typealias Row = ContentsItem.ID

    /// The book as it was when looking over began.
    public let base: Project
    public let session: ProjectSession
    public private(set) var contents: Contents
    private var findings: Findings
    /// Without them the book can still be arranged. Only nobody knows any more why it was divided this way.
    public let hasReasons: Bool
    /// Where rows were before they were left out, by the section or scene. Only ever added to, so undo needs nothing.
    private var origins: [UUID: Origin] = [:]
    private var watchers: [() -> Void] = []

    private struct Origin {
        /// The chapter of a scene, or the part a chapter was in.
        var home: SectionID?
        var zone: OutlineZone
        /// What was right above it there.
        var above: UUID?
    }

    public init(_ project: Project, findings: Findings?, folders: WorkFolders, besides owner: ProjectSession? = nil) {
        base = project
        self.findings = findings ?? Findings()
        hasReasons = findings != nil
        session = ProjectSession(trying: project, folders: folders, besides: owner)
        contents = Contents(project)
        session.observe(self) { [weak self] _ in
            guard let self else { return }
            contents.update(session.project)
            for watcher in watchers { watcher() }
        }
    }

    public var project: Project { session.project }
    public var isChanged: Bool { project != base }

    /// Calls back after every change, undo and redo.
    public func observe(_ tell: @escaping () -> Void) { watchers.append(tell) }

    // MARK: Rows

    /// Every row but the headings, in reading order.
    public var rows: [Row] {
        func all(_ items: [ContentsItem]) -> [Row] { items.flatMap { [$0.id] + all($0.children) } }
        return contents.zones.flatMap { all($0.children) }
    }

    public func isLeftOut(_ row: Row) -> Bool { row.section.flatMap(project.outline.zone(of:)) == .unplaced }

    /// The scene a row stands for, also when it stands alone under Not placed.
    private func scene(of row: Row) -> SceneID? {
        switch row {
        case .zone: nil
        case .scene(let id, _): id
        case .section(let id): project.sections[id]?.looseScene?.id
        }
    }

    /// Why it begins here, in one line.
    public func reason(for row: Row) -> String? {
        if isLeftOut(row) { return "Left out. It stays with the book, but isn’t part of it." }
        guard hasReasons else { return nil }
        let mine = "You began it here"
        switch row {
        case .zone: return nil
        case .section(let id):
            guard let section = project.sections[id] else { return nil }
            guard let reasons = findings.sections[id.uuid] else { return known(section.blocks) ?? mine }
            return Findings.sentence(reasons) ?? "Where the text begins"
        case .scene(let id, let home):
            guard let section = project.sections[home], let index = section.scenes.firstIndex(where: { $0.id == id }) else { return nil }
            if let reasons = findings.scenes[id.uuid], let sentence = Findings.sentence(reasons) { return sentence }
            if let reasons = findings.sections[id.uuid] { return Findings.sentence(reasons) }
            if index == 0 { return "Where the \(SectionNames.name(of: section.header.role).lowercased()) begins" }
            return known(section.scenes[index].blocks) ?? mine
        }
    }

    /// What the file says about the paragraph something begins with.
    private func known(_ blocks: [TextBlock]) -> String? {
        guard let first = blocks.first(where: { $0.length > 0 })?.id.uuid else { return nil }
        if findings.gaps.contains(where: { $0.next == first }) { return WordStructure.Reason.blankLine.sentence }
        return findings.hints[first]?.sentence
    }

    // MARK: Text

    /// One paragraph beside the list.
    public struct Line: Hashable, Sendable, Identifiable {
        public let id: BlockID
        public let text: String
        public let isHeading: Bool
        /// It is the end of what stands before, only to show where this begins.
        public let isBefore: Bool
        /// The title of the scene that begins here, or its number. Nil inside a scene.
        public let scene: String?
        /// The file hints at a beginning here.
        public let hint: Findings.Hint?
        public let canBeginScene: Bool
        public let canBeginChapter: Bool
    }

    /// The text of a row, after the last lines of what stands before it.
    public func lines(of row: Row) -> [Line] {
        guard let id = row.section, let section = project.sections[id] else { return [] }
        let blocks: [TextBlock]
        if case .scene(let scene, _) = row { blocks = section.scenes.first { $0.id == scene }?.blocks ?? [] } else { blocks = section.blocks }
        let before = isLeftOut(row) ? [] : self.before(blocks.first?.id, in: section)
        let isLeftOut = isLeftOut(row), usesScenes = usesScenes(section)
        var starts: [BlockID: Int] = [:]
        for (index, scene) in section.scenes.enumerated() { starts[scene.blocks[0].id] = index }
        let firstWords = section.blocks.first { $0.length > 0 }?.id
        let firstOfScenes = Set(section.scenes.compactMap { $0.blocks.first { $0.length > 0 }?.id })
        let openingBegins = section.opening.first { $0.length > 0 }?.id
        return before.map { line($0, isBefore: true) } + blocks.enumerated().compactMap { index, block in
            // An empty paragraph where nothing begins is only air.
            guard block.length > 0 || index == 0 && blocks.count == 1 else { return nil }
            var title: String?
            if row == .section(id), section.scenes.count > 1, let scene = section.scenes.firstIndex(where: { $0.blocks.first { $0.length > 0 }?.id == block.id }) {
                let own = section.scenes[scene].title.string
                title = own.isEmpty ? "Scene \(scene + 1)" : own
            }
            return line(
                block, scene: title, hint: isLeftOut ? nil : findings.hints[block.id.uuid],
                canBeginScene: !isLeftOut && usesScenes && block.length > 0 && !firstOfScenes.contains(block.id) && openingBegins != block.id,
                canBeginChapter: !isLeftOut && block.length > 0 && firstWords != block.id
            )
        }
    }

    private func line(
        _ block: TextBlock, isBefore: Bool = false, scene: String? = nil, hint: Findings.Hint? = nil,
        canBeginScene: Bool = false, canBeginChapter: Bool = false
    ) -> Line {
        let text = block.inlines.reduce(into: "") { words, inline in
            switch inline {
            case .text(let text, _): words += text.string.replacingOccurrences(of: "\u{2028}", with: "\n")
            case .picture: words += words.isEmpty ? "[Picture]" : " [Picture] "
            case .footnote, .unknown: break
            }
        }
        return Line(
            id: block.id, text: text, isHeading: block.header.kind == .heading, isBefore: isBefore, scene: scene, hint: hint,
            canBeginScene: canBeginScene, canBeginChapter: canBeginChapter
        )
    }

    private func before(_ block: BlockID?, in section: ProjectSection) -> [TextBlock] {
        let own = section.blocks, start = own.firstIndex { $0.id == block } ?? 0
        let here = own[..<start].filter { $0.length > 0 }.suffix(2)
        if !here.isEmpty { return Array(here) }
        return above(section.id).flatMap { project.sections[$0] }.map { Array($0.blocks.filter { $0.length > 0 }.suffix(2)) } ?? []
    }

    private func usesScenes(_ section: ProjectSection) -> Bool {
        section.header.role != .part && (!section.scenes.isEmpty || project.outline.zone(of: section.id) == .body)
            && ProjectForm.named(project.form).usesScenes
    }

    /// The section right above in the book that text can be added to. A part is only a heading.
    private func above(_ id: SectionID, in project: Project? = nil) -> SectionID? {
        let project = project ?? self.project
        let all = [OutlineZone.front, .body, .back].flatMap(project.outline.sections(in:))
        return all.firstIndex(of: id).flatMap { index in
            all[..<index].last { project.sections[$0].map { $0.header.role != .part } ?? false }
        }
    }

    // MARK: Joining

    /// What a row would be joined to: the scene above, or the chapter above. Nil at the beginning.
    public func joinName(_ row: Row) -> String? {
        if isLeftOut(row) { return nil }
        switch row {
        case .zone: return nil
        case .section(let id): return above(id).flatMap { contents.item(.section($0))?.shortName }
        case .scene(let id, let home):
            guard !keepsItsBeginning(row), let section = project.sections[home], let index = section.scenes.firstIndex(where: { $0.id == id }) else { return nil }
            if index == 0 { return section.opening.contains { $0.length > 0 } ? contents.item(.section(home))?.shortName : nil }
            return contents.item(.scene(section.scenes[index - 1].id, in: home))?.shortName
        }
    }

    /// In a script a scene heading begins a scene, wherever it is. Joined with the one above, it would only begin again.
    func keepsItsBeginning(_ row: Row) -> Bool {
        guard case .scene(let id, let home) = row, ProjectForm.named(project.form).isScript else { return false }
        return project.sections[home]?.scenes.first { $0.id == id }?.blocks.first { $0.length > 0 }?.kind == .sceneHeading
    }

    /// Rows of one kind, one right below the other, can become one.
    public func canJoin(_ rows: [Row]) -> Bool {
        let rows = inOrder(rows)
        guard rows.count > 1 else { return rows.first.map { joinName($0) != nil } ?? false }
        for (upper, lower) in zip(rows, rows.dropFirst()) {
            if isLeftOut(upper) || isLeftOut(lower) || keepsItsBeginning(lower) { return false }
            switch (upper, lower) {
            case (.section(let upper), .section(let lower)): if above(lower) != upper { return false }
            case (.scene(let upper, let home), .scene(let lower, let other)) where home == other:
                let scenes = project.sections[home]?.scenes.map(\.id) ?? []
                if scenes.firstIndex(of: lower) != scenes.firstIndex(of: upper).map({ $0 + 1 }) { return false }
            default: return false
            }
        }
        return true
    }

    /// One row goes on where the one above ends. Several become one. A chapter brings its scenes along, and its title
    /// becomes that of the first one, so no word and no break is lost.
    /// - Returns: the row to show next.
    @discardableResult
    public func join(_ rows: [Row]) throws -> Row? {
        let rows = inOrder(rows)
        guard canJoin(rows) else { throw EditError.nothingBefore }
        let joined = rows.count == 1 ? rows : Array(rows.dropFirst())
        try change("Join") { project, ids in
            for row in joined {
                switch row {
                case .zone: break
                case .section(let id): try self.join(section: id, in: &project, &ids)
                case .scene(let id, _): try self.join(scene: id, in: &project, &ids)
                }
            }
        }
        if rows.count > 1 { return shown(rows[0]) }
        switch rows[0] {
        case .section(let id): return project.home(of: id).flatMap { shown(.section($0)) }
        case .scene(let id, let home):
            if case .scene(let scene, let home)? = project.home(of: id) { return shown(.scene(scene, in: home)) }
            return shown(.section(home))
        case .zone: return nil
        }
    }

    /// The row that stands for this one: a chapter with one scene has no row for it.
    private func shown(_ row: Row) -> Row? {
        if contents.item(row) != nil { return row }
        return row.section.flatMap { contents.item(.section($0))?.id }
    }

    private func join(section id: SectionID, in project: inout Project, _ ids: inout IdentityMaker) throws {
        try lift(id, in: &project)
        guard let target = above(id, in: project) else { throw EditError.nothingBefore }
        let parent = project.outline.parent(of: target), zone = project.outline.zone(of: target) ?? .body
        let siblings = parent.flatMap { project.outline.node($0)?.children } ?? project.outline[zone]
        guard let index = siblings.filter({ $0.section != id }).firstIndex(where: { $0.section == target }),
              let section = project.sections[id] else { throw EditError.noSuchSection }
        try project.moveSection(id, to: zone, inside: parent, at: index + 1)

        let title = section.title, isFromText = findings.isFromText(title, of: id.uuid)
        let hasOpening = section.opening.contains { $0.length > 0 }
        if !title.isEmpty, !hasOpening, let first = section.scenes.first, first.title.isEmpty, project.sections[target]?.scenes.isEmpty == false {
            try project.updateScene(first.id) { $0.title = title }
            if isFromText { findings.noteTitle(title.string, of: first.id.uuid) }
        } else if isFromText, !title.isEmpty {
            try put([Self.heading(title, &ids)], above: hasOpening ? nil : section.scenes.first?.id, in: id, &project)
        }
        if let first = section.scenes.first, findings.scenes[first.id.uuid] == nil { findings.scenes[first.id.uuid] = findings.sections[id.uuid] }
        try project.joinSectionToPrevious(id, ids: &ids)
    }

    private func join(scene id: SceneID, in project: inout Project, _ ids: inout IdentityMaker) throws {
        guard case .scene(_, let home)? = project.home(of: id), let scene = project.sections[home]?.scenes.first(where: { $0.id == id })
        else { throw EditError.noSuchScene }
        if !scene.title.isEmpty, findings.isFromText(scene.title, of: id.uuid) {
            try put([Self.heading(scene.title, &ids)], above: id, in: home, &project)
        } else if findings.keepsBlanks, let first = scene.blocks.first(where: { $0.length > 0 })?.id.uuid,
                  let gap = findings.gaps.first(where: { $0.next == first }) {
            // It was in the text for a reason, if not for this one.
            try put((0..<gap.count).map { _ in TextBlock(id: ids.make()) }, above: id, in: home, &project)
        }
        try project.joinSceneToPrevious(id)
    }

    private static func heading(_ words: ExactString, _ ids: inout IdentityMaker) -> TextBlock {
        TextBlock(header: BlockHeader(id: ids.make(), kind: .heading, level: 1), inlines: [.text(words, .none)])
    }

    /// Puts paragraphs above the text of a scene, or of the opening.
    private func put(_ new: [TextBlock], above scene: SceneID?, in id: SectionID, _ project: inout Project) throws {
        guard let section = project.sections[id] else { throw EditError.noSuchSection }
        // An empty paragraph at the start only held the place.
        func joined(_ blocks: [TextBlock]) -> [TextBlock] { new + blocks.drop { $0.length == 0 } }
        try project.setSection(ProjectSection(
            header: section.header, opening: scene == nil ? joined(section.opening) : section.opening,
            scenes: section.scenes.map { $0.id == scene ? ProjectScene(header: $0.header, blocks: joined($0.blocks)) : $0 }
        ))
    }

    /// Changes the paragraphs of the opening or scene that says yes.
    private func edit(_ id: SectionID, in project: inout Project, _ change: (inout [TextBlock]) -> Bool) throws {
        guard let section = project.sections[id] else { throw EditError.noSuchSection }
        var opening = section.opening
        if change(&opening) { return try project.setSection(ProjectSection(header: section.header, opening: opening, scenes: section.scenes)) }
        for (index, scene) in section.scenes.enumerated() {
            var blocks = scene.blocks
            guard change(&blocks) else { continue }
            var scenes = section.scenes
            scenes[index] = ProjectScene(header: scene.header, blocks: blocks)
            return try project.setSection(ProjectSection(header: section.header, opening: section.opening, scenes: scenes))
        }
    }

    /// What is inside a part comes out of it, right below.
    private func lift(_ id: SectionID, in project: inout Project) throws {
        guard let node = project.outline.node(id), !node.children.isEmpty else { return }
        let parent = project.outline.parent(of: id), zone = project.outline.zone(of: id) ?? .body
        let siblings = parent.flatMap { project.outline.node($0)?.children } ?? project.outline[zone]
        let index = siblings.firstIndex { $0.section == id } ?? 0
        for child in node.children.reversed() { try project.moveSection(child.section, to: zone, inside: parent, at: index + 1) }
    }

    // MARK: Splitting

    /// A new scene begins at this paragraph. A sign above or at it goes, and a heading becomes its title.
    @discardableResult
    public func beginScene(at block: BlockID) throws -> Row? {
        guard let home = section(holding: block) else { throw EditError.noSuchSection }
        var made: SceneID?
        try change("New scene") { project, ids in
            made = try self.split(at: block, in: home, &project, &ids)
        }
        return made.flatMap { shown(.scene($0, in: home)) }
    }

    /// - Returns: the scene that begins there now.
    private func split(at block: BlockID, in home: SectionID, _ project: inout Project, _ ids: inout IdentityMaker) throws -> SceneID {
        try dropSpace(above: block, in: home, &project)
        guard let position = project.sections[home]?.position(of: block) else { throw EditError.noSuchSection }
        _ = try project.splitScene(at: position, in: home, ids: &ids)
        guard let scene = project.sections[home]?.scenes.first(where: { $0.blocks.contains { $0.id == block } }) else { throw EditError.noSuchScene }
        if let title = Self.title(of: scene.blocks, isChapter: false) {
            try project.updateScene(scene.id) { $0.title = title }
            findings.noteTitle(title.string, of: scene.id.uuid)
            try drop(block, in: home, &project)
        } else if let first = scene.blocks.first, scene.blocks.count > 1, Self.isSign(first) {
            try drop(block, in: home, &project)
        }
        return scene.id
    }

    /// A new chapter begins at this paragraph, with everything up to the next one.
    @discardableResult
    public func beginChapter(at block: BlockID) throws -> Row? {
        guard let home = section(holding: block) else { throw EditError.noSuchSection }
        var made: SectionID?
        try change("New \(SectionNames.name(of: usualRole).lowercased())") { project, ids in
            made = try self.splitChapter(at: block, in: home, &project, &ids)
        }
        return made.flatMap { shown(.section($0)) }
    }

    private var usualRole: SectionRole { ProjectForm.named(project.form).usualSection.role }
    /// What this kind of book is made of, such as "chapter".
    public var chapterName: String { SectionNames.name(of: usualRole).lowercased() }

    private func splitChapter(at block: BlockID, in home: SectionID, _ project: inout Project, _ ids: inout IdentityMaker) throws -> SectionID {
        try dropSpace(above: block, in: home, &project)
        guard let old = project.sections[home], let position = old.position(of: block), let zone = project.outline.zone(of: home)
        else { throw EditError.noSuchSection }
        let scene = old.scenes.first { $0.blocks.first { $0.length > 0 }?.id == block }
        let new = try project.splitSection(home, at: position, ids: &ids)
        var role = zone == .body ? usualRole : old.header.role
        // Text that belongs to the story had ended up before it. From the last of those pages it goes where it belongs.
        let isLastInFront = zone == .front && project.outline[.front].last?.section == new
        if isLastInFront {
            role = usualRole
            try project.moveSection(new, to: .body, at: 0)
        } else if old.header.role == .part {
            try project.moveSection(new, to: zone, inside: home, at: 0)
        }
        try project.updateSection(new) { $0.role = role }
        guard var section = project.sections[new] else { throw EditError.noSuchSection }
        if role == usualRole, section.scenes.isEmpty, ProjectForm.named(project.form).usesScenes {
            section = ProjectSection(header: section.header, opening: [], scenes: [ProjectScene(id: ids.make(), blocks: section.opening)])
            try project.setSection(section)
        }
        if let scene, !scene.title.isEmpty {
            // The scene had the name. Now the chapter has it.
            try project.updateSection(new) { $0.title = scene.title }
            try project.updateScene(scene.id) { $0.title = "" }
            if findings.isFromText(scene.title, of: scene.id.uuid) { findings.noteTitle(scene.title.string, of: new.uuid) }
        } else if let title = Self.title(of: section.blocks, isChapter: true) {
            let named = WordStructure.role(ofLine: title.string)
            try project.updateSection(new) {
                $0.title = title
                if role == self.usualRole, let named, [.prologue, .epilogue].contains(named) { $0.role = named }
            }
            findings.noteTitle(title.string, of: new.uuid)
            try drop(block, in: new, &project)
        } else if section.blocks.count > 1, let first = section.blocks.first, Self.isSign(first) {
            try drop(block, in: new, &project)
        }
        if let scene { findings.sections[new.uuid] = findings.scenes[scene.id.uuid] }
        return new
    }

    /// The first line, if it is a title without anyone having to say so.
    private static func title(of blocks: [TextBlock], isChapter: Bool) -> ExactString? {
        guard let first = blocks.first, let words = titleWords(first) else { return nil }
        let isTitle = first.header.kind == .heading || isChapter && WordStructure.role(ofLine: words) != nil
        return isTitle ? ExactString(words) : nil
    }

    /// Words that can stand in a title without losing anything: no note and no picture among them.
    private static func titleWords(_ block: TextBlock) -> String? {
        guard block.inlines.allSatisfy({ if case .text = $0 { true } else { false } }) else { return nil }
        let words = block.plainText.trimmingCharacters(in: .whitespaces)
        return words.isEmpty || words.count > 120 || WordStructure.isSign(words) ? nil : words
    }

    private static func isSign(_ block: TextBlock) -> Bool {
        block.inlines.allSatisfy { if case .text = $0 { true } else { false } } && WordStructure.isSign(block.plainText)
    }

    /// The blank lines of the file above a beginning. They were only there to show it. Joining puts them back.
    private func dropSpace(above block: BlockID, in id: SectionID, _ project: inout Project) throws {
        guard findings.gaps.contains(where: { $0.next == block.uuid }) else { return }
        try edit(id, in: &project) { blocks in
            guard let index = blocks.firstIndex(where: { $0.id == block }) else { return false }
            let start = blocks[..<index].lastIndex { $0.length > 0 }.map { $0 + 1 } ?? 0
            blocks.removeSubrange(start..<index)
            return true
        }
    }

    private func drop(_ block: BlockID, in id: SectionID, _ project: inout Project) throws {
        try edit(id, in: &project) { blocks in
            guard let index = blocks.firstIndex(where: { $0.id == block }) else { return false }
            blocks.remove(at: index)
            return true
        }
    }

    private func section(holding block: BlockID) -> SectionID? { project.sections.values.first { $0.position(of: block) != nil }?.id }

    // MARK: From one kind to the other

    /// A scene that should be a chapter of its own.
    public func canBecomeChapter(_ row: Row) -> Bool {
        guard !isLeftOut(row), case .scene(let id, let home) = row, let section = project.sections[home],
              let first = section.scenes.first(where: { $0.id == id })?.blocks.first(where: { $0.length > 0 }) else { return false }
        return section.blocks.first { $0.length > 0 }?.id != first.id
    }

    @discardableResult
    public func becomeChapter(_ row: Row) throws -> Row? {
        guard canBecomeChapter(row), case .scene(let id, let home) = row,
              let first = project.sections[home]?.scenes.first(where: { $0.id == id })?.blocks.first(where: { $0.length > 0 })
        else { throw EditError.noSuchScene }
        return try beginChapter(at: first.id)
    }

    // MARK: Titles

    public func rename(_ row: Row, to title: String) throws {
        guard let item = contents.item(row), title != (item.hasOwnTitle ? item.title : "") else { return }
        try session.rename(item, to: title)
    }

    /// The first line of something without a title, if it could be one.
    public func firstLine(of row: Row) -> String? {
        guard let item = contents.item(row), !item.hasOwnTitle, let block = firstBlock(of: row) else { return nil }
        return Self.titleWords(block)
    }

    private func firstBlock(of row: Row) -> TextBlock? {
        guard let section = row.section.flatMap({ project.sections[$0] }) else { return nil }
        let blocks = scene(of: row).flatMap { id in section.scenes.first { $0.id == id }?.blocks } ?? section.blocks
        // The only line of all is the text, not its title.
        guard blocks.count(where: { $0.length > 0 }) > 1 else { return nil }
        return blocks.first { $0.length > 0 }
    }

    /// The first line leaves the text and stands above it.
    public func useFirstLine(of row: Row) throws {
        guard let words = firstLine(of: row), let block = firstBlock(of: row), let home = row.section else { throw EditError.noSuchSection }
        let scene = scene(of: row)
        try change("Use first line as title") { project, _ in
            if let scene {
                try project.updateScene(scene) { $0.title = ExactString(words) }
            } else {
                try project.updateSection(home) { $0.title = ExactString(words) }
            }
            try self.drop(block.id, in: home, &project)
            self.findings.noteTitle(words, of: scene?.uuid ?? home.uuid)
        }
    }

    // MARK: Leaving out

    public func canLeaveOut(_ rows: [Row]) -> Bool { !rows.isEmpty && rows.allSatisfy { !isLeftOut($0) && $0.section != nil } }

    /// Takes rows out of the book, to Not placed. Their words stay with the project and can come back at any time.
    @discardableResult
    public func leaveOut(_ rows: [Row]) throws -> Row? {
        let chosen = Set(rows), all = self.rows
        // A chapter takes its scenes along.
        let rows = inOrder(rows).filter { row in
            if case .scene(_, let home) = row { return !chosen.contains(.section(home)) }
            return true
        }
        guard canLeaveOut(rows) else { throw EditError.noSuchSection }
        let next = all.last(where: rows.contains).flatMap { last in all[(all.firstIndex(of: last)! + 1)...].first { !isLeftOut($0) } }
        let previous = rows.first.flatMap { first in all[..<all.firstIndex(of: first)!].last }
        try change("Leave out") { project, ids in
            for row in rows {
                switch row {
                case .zone: break
                case .section(let id):
                    // With its part gone, a chapter that was chosen as well is still where it was.
                    guard project.sections[id] != nil else { continue }
                    try self.lift(id, in: &project)
                    let zone = project.outline.zone(of: id) ?? .body, parent = project.outline.parent(of: id)
                    let siblings = parent.flatMap { project.outline.node($0)?.children } ?? project.outline[zone]
                    let index = siblings.firstIndex { $0.section == id } ?? 0
                    self.origins[id.uuid] = Origin(home: parent, zone: zone, above: index > 0 ? siblings[index - 1].section.uuid : nil)
                    try project.moveSection(id, to: .unplaced)
                case .scene(let id, _):
                    guard case .scene(_, let home)? = project.home(of: id), let scenes = project.sections[home]?.scenes else { continue }
                    let index = scenes.firstIndex { $0.id == id } ?? 0
                    self.origins[id.uuid] = Origin(home: home, zone: .body, above: index > 0 ? scenes[index - 1].id.uuid : nil)
                    try project.setAside(id, ids: &ids)
                }
            }
        }
        return [next, previous].compactMap { $0.flatMap(shown) }.first
    }

    private func origin(of row: Row) -> Origin? {
        // A scene inside a chapter that was left out goes back with it.
        guard isLeftOut(row), case .section(let id) = row else { return nil }
        return origins[id.uuid] ?? scene(of: row).flatMap { origins[$0.uuid] }
    }

    /// Only for what was left out just now. What was under Not placed before has no place to go back to.
    public func canPutBack(_ rows: [Row]) -> Bool { !rows.isEmpty && rows.allSatisfy { origin(of: $0) != nil } }

    /// Back to where it was, or right next to it if that has changed.
    @discardableResult
    public func putBack(_ rows: [Row]) throws -> Row? {
        let rows = inOrder(rows)
        guard canPutBack(rows) else { throw EditError.noSuchSection }
        let scenes = rows.map(scene(of:))
        try change("Put back") { project, ids in
            for (row, scene) in zip(rows, scenes) {
                guard let id = row.section, let origin = self.origin(of: row) else { continue }
                if scene != nil, let old = origin.home, let home = project.home(of: old) {
                    let index = project.sections[home]?.scenes.firstIndex { $0.header.id.uuid == origin.above }.map { $0 + 1 } ?? 0
                    try project.moveLooseScene(from: id, to: home, at: index, ids: &ids)
                } else {
                    let parent = origin.home.flatMap { project.outline.node($0) == nil ? nil : $0 }
                    let siblings = parent.flatMap { project.outline.node($0)?.children } ?? project.outline[origin.zone]
                    let index = siblings.firstIndex { $0.section.uuid == origin.above }.map { $0 + 1 } ?? 0
                    try project.moveSection(id, to: origin.zone, inside: parent, at: index)
                }
            }
        }
        if let scene = scenes.first ?? nil, case .scene(let id, let home)? = project.home(of: scene) { return shown(.scene(id, in: home)) }
        return rows.first.flatMap(shown)
    }

    // MARK: Moving

    public func moves(_ row: Row) -> Moves? { Moves(row, in: project, contents) }

    @discardableResult
    public func move(_ moves: Moves, to slot: Slot, isStep: Bool = false) throws -> Row? {
        let scene = scene(of: moves.id)
        try session.move(moves, to: slot, isStep: isStep)
        if let scene, case .scene(let id, let home)? = project.home(of: scene) { return shown(.scene(id, in: home)) }
        return shown(moves.id)
    }

    // MARK: Blank lines

    public var asksAboutBlankLines: Bool { findings.asksAboutBlankLines }

    /// Whether blank lines separate scenes now. Nil if some do and some don't.
    public var blankLinesSeparate: Bool? {
        let begin = beginnings
        var isAny = false, isAll = true
        for gap in findings.gaps where !gap.isLarge {
            guard let isBeginning = begin[gap.next] else { continue }
            if isBeginning { isAny = true } else { isAll = false }
        }
        return isAny == isAll ? isAny : isAny ? nil : false
    }

    /// Every paragraph with words in the book, and whether a scene or section begins with it.
    private var beginnings: [UUID: Bool] {
        var found: [UUID: Bool] = [:]
        for id in [OutlineZone.front, .body, .back].flatMap(project.outline.sections(in:)) {
            guard let section = project.sections[id] else { continue }
            for blocks in [section.opening] + section.scenes.map(\.blocks) {
                var isFirst = true
                for block in blocks where block.length > 0 {
                    found[block.id.uuid] = isFirst
                    isFirst = false
                }
            }
        }
        return found
    }

    /// The answer to the one question about blank lines, for all of them at once. Titles the author gave stay.
    public func setBlankLines(separate: Bool) throws {
        let begin = beginnings
        let gaps = findings.gaps.filter { begin[$0.next] == !separate && (separate || !$0.isLarge) }
        try change("Blank lines") { project, ids in
            var homes: [UUID: SectionID] = [:]
            for section in project.sections.values { for block in section.blocks { homes[block.id.uuid] = section.id } }
            for gap in gaps {
                guard let home = homes[gap.next], let section = project.sections[home] else { continue }
                if separate {
                    guard self.usesScenes(section) else { continue }
                    _ = try self.split(at: BlockID(gap.next), in: home, &project, &ids)
                } else if let scene = section.scenes.first(where: { $0.blocks.first { $0.length > 0 }?.id.uuid == gap.next }),
                          section.scenes.first?.id != scene.id, scene.title.isEmpty {
                    try self.join(scene: scene.id, in: &project, &ids)
                }
            }
        }
    }

    // MARK: Changing

    public func inOrder(_ rows: [Row]) -> [Row] { self.rows.filter(rows.contains) }

    private func change(_ name: String, _ body: (inout Project, inout IdentityMaker) throws -> Void) throws {
        // What is known about titles is part of the change, so it must not outlive one that failed.
        let known = findings
        do {
            try session.change(name) { project, ids in
                try body(&project, &ids)
                return nil
            }
        } catch {
            findings = known
            throw error
        }
    }

    public var undoName: String? { session.undoName }
    public var redoName: String? { session.redoName }
    @discardableResult public func undo() -> Bool { session.undo() }
    @discardableResult public func redo() -> Bool { session.redo() }
}
