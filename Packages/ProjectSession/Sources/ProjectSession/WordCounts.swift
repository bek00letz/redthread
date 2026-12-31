import Foundation
import ProjectModel

/// How many words there are, in everything that can have a target.
public struct WordCounts: Hashable, Sendable {
    public fileprivate(set) var book = 0
    fileprivate var sections: [SectionID: Int] = [:]
    fileprivate var scenes: [SceneID: Int] = [:]

    public func words(in target: WordTarget) -> Int? {
        switch target {
        case .book: book
        case .section(let id): sections[id]
        case .scene(let id): scenes[id]
        case .day: nil
        }
    }
}

/// Counts away from the main thread, so a long book never holds up a key. It remembers every paragraph, and counts
/// only those that changed.
public actor WordCounter {
    private var known: [BlockID: (block: TextBlock, words: Int)] = [:]
    /// How many paragraphs had to be read the last time. For tests.
    private(set) var read = 0

    public init() {}

    public func count(_ project: Project) -> WordCounts {
        var counts = WordCounts(), current: [BlockID: (block: TextBlock, words: Int)] = [:], own: [SectionID: Int] = [:]
        read = 0
        func words(_ blocks: [TextBlock]) -> Int {
            blocks.reduce(0) { total, block in
                let words: Int
                if let known = known[block.id], known.block == block {
                    words = known.words
                } else {
                    words = block.wordCount
                    read += 1
                }
                current[block.id] = (block, words)
                return total + words
            }
        }
        for (id, section) in project.sections {
            var total = words(section.opening)
            for scene in section.scenes {
                let count = words(scene.blocks)
                counts.scenes[scene.id] = count
                total += count
            }
            own[id] = total
        }
        known = current
        // A part is as long as its chapters.
        for id in project.outline.all {
            counts.sections[id] = (project.outline.node(id)?.all ?? [id]).reduce(0) { $0 + (own[$1] ?? 0) }
        }
        counts.book = project.outline.counted.reduce(0) { $0 + (own[$1] ?? 0) }
        return counts
    }
}

/// What the author can set a number of words for.
public enum WordTarget: Hashable, Sendable {
    case book, day
    case section(SectionID)
    case scene(SceneID)
}

extension Project {
    /// Nil without a target. The file says the same with a nought.
    public func words(aimedAt target: WordTarget) -> Int? {
        let number: Int? = switch target {
        case .book: wordTarget
        case .day: dayTarget
        case .section(let id): sections[id].flatMap { $0.header.wordTarget ?? $0.looseScene?.header.record.wordTarget }
        case .scene(let id): sections.values.lazy.flatMap(\.scenes).first { $0.id == id }?.header.record.wordTarget
        }
        return number.flatMap { $0 > 0 ? $0 : nil }
    }
}

extension ProjectSession {
    /// Far beyond any book. It only keeps a slip on the keyboard from filling the panel.
    public static let mostWords = 99_999_999

    /// - Parameter words: nil or nought for no target.
    public func setTarget(_ words: Int?, for target: WordTarget) throws {
        let words = words.flatMap { $0 > 0 ? min($0, Self.mostWords) : nil }
        try change("Word target") { project, _ in
            switch target {
            case .book: project.wordTarget = words
            case .day: project.dayTarget = words
            case .section(let id):
                try project.updateSection(id) { $0.wordTarget = words }
                // The row of a scene without a home stands for both, so both have to say the same.
                if let scene = project.sections[id]?.looseScene { try project.updateScene(scene.id) { $0.wordTarget = words } }
            case .scene(let id): try project.updateScene(id) { $0.wordTarget = words }
            }
            return nil
        }
    }
}

// MARK: - In words

extension SectionNames {
    /// How a sentence speaks of the section the author is in: "this chapter", "the prologue".
    /// - Returns: nil for one that is only a holder and has no word of its own.
    static func inSentence(_ section: ProjectSection) -> String? {
        let role = section.header.role
        if role == .loose { return section.looseScene == nil ? nil : "this scene" }
        return (isCounted(role) ? "this " : "the ") + name(of: role).lowercased()
    }

    /// The same for the beginning of a line: "This chapter".
    public static func pointing(at section: ProjectSection) -> String {
        let name = inSentence(section) ?? "this text"
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    /// What the whole is called in this form.
    public static func whole(_ form: FormID) -> String {
        switch form {
        case .shortStory: "story"
        case .screenplay: "screenplay"
        case .stagePlay: "play"
        default: "book"
        }
    }
}

/// The line at the bottom of the sidebar: how long the section is that the author is in.
public struct WordLine: Hashable, Sendable {
    /// "1,240 words in this chapter", or "1,240 of 2,000" with a target.
    public let text: String
    /// Where there is no room for all of it: "1,240 words".
    public let short: String
    /// Everything, for VoiceOver and for pointing at it.
    public let spoken: String

    /// - Parameter section: where the author is. Without one the line is about the whole.
    public init(_ counts: WordCounts, in project: Project, at section: SectionID?) {
        let section = section.flatMap { project.sections[$0] }
        let target = section.map { WordTarget.section($0.id) } ?? .book
        let count = counts.words(in: target) ?? 0
        let place = section.map { SectionNames.inSentence($0).map { "in \($0)" } ?? "here" }
            ?? "in the \(SectionNames.whole(project.form))"
        short = Self.words(count)
        if let aim = project.words(aimedAt: target) {
            text = "\(count.formatted()) of \(aim.formatted())"
            spoken = "\(text) words \(place)"
        } else {
            text = "\(short) \(place)"
            spoken = text
        }
    }

    public static func words(_ count: Int) -> String {
        count == 0 ? "No words" : count == 1 ? "1 word" : "\(count.formatted()) words"
    }

    /// What was written today. What was deleted is only mentioned if there was any.
    public static func today(_ change: WordChange) -> String {
        let written = "\(change.added.formatted()) written"
        return change.removed == 0 ? written : "\(written), \(change.removed.formatted()) deleted"
    }
}
