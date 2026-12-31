import Foundation
import ProjectModel

/// What the author can choose about pages, and all of it: which kind, and how large. A script has one kind of page, which its
/// form says, so there it is only the paper.
public struct PageChoice: Hashable, Sendable {
    public let kind: PageKind, size: PaperSize
    /// The pages of a screenplay or a play. Nil for everything else.
    public let script: ProjectForm.PageLayout?

    public static let kinds: [PageKind] = [.manuscript, .book]
    public static func sizes(for kind: PageKind) -> [PaperSize] { kind == .book ? [.a5, .digest] : [.a4, .letter] }

    /// The United States have sizes of their own. Word files go by the same rule.
    public static func usualSize(for kind: PageKind, in region: Locale = .current) -> PaperSize {
        sizes(for: kind)[region.measurementSystem == .us ? 1 : 0]
    }

    /// - Parameter size: nil for the usual one. One that isn't for this kind counts as none.
    public init(_ kind: PageKind, _ size: PaperSize? = nil, script: ProjectForm.PageLayout? = nil, in region: Locale = .current) {
        self.script = script
        self.kind = Self.kinds.contains(kind) && script == nil ? kind : .manuscript
        self.size = Self.sizes(for: self.kind).first { $0 == size } ?? Self.usualSize(for: self.kind, in: region)
    }

    public init(_ project: Project, in region: Locale = .current) {
        let form = ProjectForm.named(project.form)
        self.init(project.pages?.kind ?? .manuscript, project.pages?.size, script: form.isScript ? form.pageLayout : nil, in: region)
    }

    /// Everything there is to choose from beside this one.
    public var all: [PageChoice] {
        (script == nil ? [PageKind.book, .manuscript] : [.manuscript]).flatMap { kind in
            Self.sizes(for: kind).map { PageChoice(kind, $0, script: script) }
        }
    }

    /// Writes it into the project, beside whatever else is there.
    public func save(in project: inout Project) {
        if project.pages == nil { project.pages = PagePlan(kind: kind, size: size) } else { project.pages?.choose(kind, size) }
    }

    public var design: PageDesign { design(on: Self.measure(size)) }

    /// - Parameter paper: what is in the printer. A manuscript fills it, whatever it is. A book page keeps its size, and so does a
    ///   script on paper that isn't about as large.
    public func design(on paper: PageDesign.Size) -> PageDesign {
        if let script {
            let size = PageDesign.holdsScript(paper) ? paper : Self.measure(size)
            return script == .stagePlayPages ? .stagePlay(size) : .screenplay(size)
        }
        return kind == .book ? .book(Self.measure(size)) : .manuscript(paper)
    }

    private static func measure(_ size: PaperSize) -> PageDesign.Size {
        switch size {
        case .letter: .letter
        case .a5: .a5
        case .digest: .digest
        default: .a4
        }
    }

    // MARK: Words

    public static func name(of kind: PageKind) -> String { kind == .book ? "Book pages" : "Manuscript" }

    public static func name(of size: PaperSize) -> String {
        switch size {
        case .letter: "US Letter"
        case .a5: "A5"
        case .digest: "5.5 × 8.5 in"
        default: "A4"
        }
    }

    /// What these pages are called.
    public var name: String { script.map { $0 == .stagePlayPages ? "Stage play" : "Screenplay" } ?? Self.name(of: kind) }

    /// Both in a few words.
    public var shortName: String { "\(kind == .book ? "Book" : name), \(Self.name(of: size))" }

    public var explanation: String {
        if let script {
            return script == .stagePlayPages ? "The usual pages of a play, with the names in the middle." : "The usual pages of a screenplay, about a minute each."
        }
        return kind == .book ? "Set like a printed book, with the chapter at the top." : "Double spaced, with author, title and number on every page."
    }
}
