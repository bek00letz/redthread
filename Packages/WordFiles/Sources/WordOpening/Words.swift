import Foundation
import ProjectModel
import ProjectSession
import WordFiles

/// What was found in a file, in the words of the project.
public struct BookSummary: Hashable, Sendable {
    public let chapters: Int
    public let scenes: Int
    /// Only then are scenes worth a word.
    private let isDividedIntoScenes: Bool
    /// A script is counted in scenes. Whatever holds them, such as acts, comes after that.
    private let isScript: Bool
    public let words: Int
    /// Parts, a prologue and the like, by name.
    private let others: [String]
    private let one: String
    private let many: String

    /// - Parameter words: if they were counted already.
    public init(_ project: Project, words: Int? = nil) {
        let form = ProjectForm.named(project.form), usual = form.usualSection.role
        isScript = form.isScript
        let sections = project.outline.sections(in: .body).compactMap { project.sections[$0] }
        // One piece without a title is a text that nothing divides.
        let isWhole = sections.count == 1 && sections[0].title.isEmpty && sections[0].header.role == usual
        chapters = isWhole ? 0 : sections.count { $0.header.role == usual }
        scenes = sections.reduce(0) { $0 + $1.scenes.count }
        isDividedIntoScenes = sections.contains { $0.scenes.count > 1 }
        self.words = words ?? project.wordCount
        one = SectionNames.name(of: usual).lowercased()
        many = Self.many(one)
        var counts: [(name: String, count: Int)] = []
        for id in OutlineZone.allCases.filter({ $0 != .unplaced }).flatMap(project.outline.sections(in:)) {
            guard let role = project.sections[id]?.header.role, role != usual || form.isScript && !isWhole else { continue }
            let name = SectionNames.name(of: role).lowercased()
            if let index = counts.firstIndex(where: { $0.name == name }) { counts[index].count += 1 } else { counts.append((name, 1)) }
        }
        others = counts.map { $0.count == 1 ? "1 \($0.name)" : "\($0.count) \(Self.many($0.name))" }
    }

    private static func many(_ name: String) -> String {
        if name.hasSuffix("s") { return name }
        return name.hasSuffix("y") ? name.dropLast() + "ies" : name + "s"
    }

    /// "12 chapters, 48,210 words".
    public var title: String {
        let words = WordLine.words(words)
        if isScript { return "\(scenes == 1 ? "1 scene" : "\(scenes.formatted()) scenes"), \(words)" }
        return chapters == 0 ? "\(words), not divided into \(many)" : "\(chapters == 1 ? "1 \(one)" : "\(chapters.formatted()) \(many)"), \(words)"
    }

    /// What else there is, in a sentence. Nil if there is nothing to add.
    public var details: String? {
        var parts = others
        if isDividedIntoScenes, !isScript { parts.append("\(scenes.formatted()) scenes") }
        if !parts.isEmpty { return "There \(parts[0].hasPrefix("1 ") ? "is" : "are") also \(parts.formatted(.list(type: .and)))." }
        return chapters == 0 && !isScript ? "You can divide it when you look it over, or at any time while you write." : nil
    }
}

extension WordReport {
    /// Everything that did not come across, counted.
    public var lossCount: Int { lines(.leftOut).reduce(0) { $0 + $1.count } }

    /// "3 things didn’t come across."
    public func lossWords(from source: BookSource) -> String {
        switch lossCount {
        case 0: source.nothingLost
        case 1: "1 thing didn’t come across."
        default: "\(lossCount.formatted()) things didn’t come across."
        }
    }

    /// The parts of the list as the author reads them. What was simply kept is no news.
    public struct Chapter: Hashable, Sendable {
        public let title: String
        public let lines: [Line]
    }

    public var chapters: [Chapter] {
        [Chapter(title: "Left out", lines: lines(.leftOut)), Chapter(title: "Changed on the way", lines: lines(.changed))].filter { !$0.lines.isEmpty }
    }

    /// The whole list as text, for the clipboard.
    public var plainText: String {
        chapters.map { chapter in
            ([chapter.title, ""] + chapter.lines.flatMap { line in
                [line.sentence] + line.items.filter { !$0.text.isEmpty }.map { "    " + $0.shown }
            }).joined(separator: "\n")
        }.joined(separator: "\n\n")
    }
}

extension WordReport.Item {
    /// Where it was: how the paragraph begins. Nil if that is not known, or if its own words say as much.
    public var near: String? { place.flatMap { $0.near.isEmpty || $0.near == text ? nil : $0.near } }

    public var nearWords: String? { near.map { "(near “\($0)”)" } }
    public var words: String { text.replacingOccurrences(of: "\u{2028}", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines) }
    public var shown: String { [words, nearWords].compactMap { $0 }.joined(separator: " ") }
}

extension Arrival {
    /// For the bar above the page.
    public var words: String { "\(Quoted.name(file)) is here: \(found). \(report.lossWords(from: source))" }
}

extension WordFileError {
    /// Whatever went wrong while a file was read. An error nobody foresaw means that the file can't be read.
    public init(_ error: any Error) {
        if let known = error as? WordFileError { self = known } else { self = .unreadable }
    }

    /// For a file by its name.
    public func words(for name: String) -> Explanation { Explanation("\(Quoted.name(name)) can’t be opened", "\(message) \(suggestion)") }
}

/// What the author wants to happen when a Word file or a Pages document is opened.
public enum OpeningChoice: String, Hashable, Sendable, CaseIterable {
    case ask, startWriting = "start-writing", lookOver = "look-over"

    public var name: String {
        switch self {
        case .ask: "Ask each time"
        case .startWriting: "Start writing"
        case .lookOver: "Look it over first"
        }
    }

    /// Whether the dialog is needed. A question about the text itself is never answered by an old choice.
    public func asks(_ question: ReadFile.Question?) -> Bool { self == .ask || question != nil }
}
