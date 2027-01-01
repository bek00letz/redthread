import Foundation
import LanguageModels
import ProjectModel
import StoryMemory

/// One of the invented stories, as a project. The recorder and the tests build it the same way, so a
/// recorded answer belongs to exactly the passage the tests ask about.
public struct PracticeStory: Sendable {
    public struct Mark: Hashable, Sendable {
        public var isPerson: Bool
        public var isTitle: Bool
        /// Has a name, and is neither a person nor a place: a boat, a dog, a firm.
        public var isThing = false
        public var who: String
        public var block: BlockID
        public var range: Range<Int>
        public var words: String
    }

    public var name: String
    public var project: Project
    /// Marked by hand, where the story has marks.
    public var marks: [Mark]

    /// The two stories of this repository.
    public static func all() throws -> [PracticeStory] { [try cutRope(), try second()] }

    public static func cutRope() throws -> PracticeStory {
        let folder = root.appending(path: "Fixtures/Stories/cut-rope")
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "txt" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        return try PracticeStory(name: "cut-rope", chapters: files.map { try String(contentsOf: $0, encoding: .utf8) })
    }

    /// Openings of three novels in the public domain, and a page in two alphabets. Marked for the engine.
    public static func novels() throws -> [PracticeStory] {
        try ["dracula-chapter-1", "pride-and-prejudice-chapter-3", "treasure-island-chapter-7", "two-alphabets"].map { name in
            try PracticeStory(name: name, chapters: [String(contentsOf: root.appending(path: "Engine/Fixtures/names/\(name).txt"), encoding: .utf8)])
        }
    }

    public static func second() throws -> PracticeStory { try marked("second-story") }

    /// Kept for one score of the finder of names, taken once that was done.
    public static func third() throws -> PracticeStory { try marked("third-story") }

    private static func marked(_ name: String) throws -> PracticeStory {
        let text = try String(contentsOf: fixtures.appending(path: "\(name).txt"), encoding: .utf8)
        return try PracticeStory(name: name, chapters: ("\n" + text).components(separatedBy: "\n# ").dropFirst().map {
            $0.drop { $0 != "\n" }.trimmingCharacters(in: .newlines)
        })
    }

    public static var root: URL {
        URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../..").standardizedFileURL
    }

    public static var fixtures: URL { root.appending(path: "Packages/StoryMemory/Tests/StoryMemoryTests/Fixtures") }
    public static func recording(of story: String) -> URL { fixtures.appending(path: "recorded-\(story).json") }

    /// Chapters of paragraphs with an empty line between them. Marks look like `{p:id|words}`.
    public init(name: String, chapters: [String], language: LanguageTag = "en") throws {
        self.name = name
        var ids = IdentityMaker(Dice(seed: 7))
        var project = Project(id: ids.make(), language: language)
        var marks: [Mark] = []
        for chapter in chapters {
            let id = try project.addSection(role: .chapter, ids: &ids)
            var blocks: [TextBlock] = []
            for paragraph in chapter.components(separatedBy: "\n\n") where !paragraph.allSatisfy(\.isWhitespace) {
                let block: BlockID = ids.make()
                let (text, found) = Self.unmarked(paragraph.trimmingCharacters(in: .newlines), in: block)
                blocks.append(TextBlock(id: block, text: ExactString(text)))
                marks += found
            }
            try project.setSection(ProjectSection(header: project.sections[id]!.header, opening: blocks))
        }
        self.project = project
        self.marks = marks
    }

    static func unmarked(_ text: String, in block: BlockID) -> (String, [Mark]) {
        var plain = "", marks: [Mark] = [], rest = text[...]
        while let open = rest.firstIndex(of: "{"), let close = rest[open...].firstIndex(of: "}"),
              let colon = rest[open...].firstIndex(of: ":"), let bar = rest[open...].firstIndex(of: "|") {
            plain += rest[..<open]
            let words = String(rest[rest.index(after: bar)..<close]), kind = rest[rest.index(after: open)..<colon]
            let start = plain.utf16.count
            marks.append(Mark(
                isPerson: kind != "l" && kind != "o", isTitle: kind == "t", isThing: kind == "o", who: String(rest[rest.index(after: colon)..<bar]),
                block: block, range: start..<(start + words.utf16.count), words: words
            ))
            plain += words
            rest = rest[rest.index(after: close)...]
        }
        return (plain + rest, marks)
    }
}

/// The same numbers every time for the same seed.
public struct Dice: RandomNumberGenerator, Sendable {
    private var state: UInt64
    public init(seed: UInt64) { state = seed }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Raw answers of a real model, kept with the passage each one was given for.
public struct Recording: Codable, Sendable {
    public struct Entry: Codable, Sendable {
        public var passage: String
        public var answer: Suggestion?
        public var problem: ModelProblem?

        public init(passage: String, answer: Suggestion?, problem: ModelProblem?) {
            self.passage = passage
            self.answer = answer
            self.problem = problem
        }
    }

    /// Which model answered.
    public var model: String
    public var entries: [Entry]

    public init(model: String, entries: [Entry]) {
        self.model = model
        self.entries = entries
    }
}
