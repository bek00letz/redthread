import Foundation

public struct FormID: OpenName {
    public let name: ExactString
    public init(name: ExactString) { self.name = name }

    public static let novel: FormID = "novel"
    public static let novella: FormID = "novella"
    public static let shortStory: FormID = "short-story"
    public static let storyCollection: FormID = "story-collection"
    public static let memoir: FormID = "memoir"
    public static let essays: FormID = "essays"
    public static let narrativeNonfiction: FormID = "narrative-nonfiction"
    public static let childrensBook: FormID = "childrens-book"
    public static let verse: FormID = "verse"
    public static let screenplay: FormID = "screenplay"
    public static let stagePlay: FormID = "stage-play"
}

/// What a form offers. Entirely data: adding a form means adding a row here, not new code.
/// Nothing in a project is refused because its form does not list it.
public struct ProjectForm: Hashable, Sendable, Identifiable {
    public struct TextElement: Hashable, Sendable {
        public var kind: BlockKind
        /// For headings: 1 is the largest.
        public var level: Int?
        /// What Return leads to from the end of this element.
        public var next: BlockKind

        public init(_ kind: BlockKind, level: Int? = nil, next: BlockKind) {
            self.kind = kind
            self.level = level
            self.next = next
        }

        /// Whether a paragraph is one of these. A heading without a level is a large one.
        public func describes(_ header: BlockHeader) -> Bool {
            header.kind == kind && (kind != .heading || header.level ?? 1 == level ?? 1)
        }
    }

    /// A section the author can add, and where it belongs.
    public struct Offer: Hashable, Sendable {
        public enum Place: Hashable, Sendable {
            /// After the section the author is in.
            case next
            /// Around the section the author is in and those that follow it.
            case around
            /// Before or after everything else in the body.
            case first, last
            /// In front or back matter, in the order the form lists them.
            case listed
        }

        public var role: SectionRole
        public var zone: OutlineZone
        public var place: Place

        public init(role: SectionRole, zone: OutlineZone, place: Place) {
            self.role = role
            self.zone = zone
            self.place = place
        }

        /// A project has one of these at most. There can be any number of chapters and parts.
        public var isSingle: Bool { place != .next && place != .around }
    }

    /// Whether separate pieces share one story world to begin with.
    public enum Memory: String, Hashable, Sendable { case shared, perPiece }

    public struct PageLayout: OpenName {
        public let name: ExactString
        public init(name: ExactString) { self.name = name }

        public static let bookPages: PageLayout = "book-pages"
        public static let spreads: PageLayout = "spreads"
        public static let screenplayPages: PageLayout = "screenplay-pages"
        public static let stagePlayPages: PageLayout = "stage-play-pages"
    }

    public struct FileFormat: OpenName {
        public let name: ExactString
        public init(name: ExactString) { self.name = name }

        public static let word: FileFormat = "word"
        public static let epub: FileFormat = "epub"
        public static let pdf: FileFormat = "pdf"
        public static let fountain: FileFormat = "fountain"
        public static let finalDraft: FileFormat = "final-draft"
    }

    public var id: FormID
    /// Offered for the body, the most usual first.
    public var bodyRoles: [SectionRole]
    public var frontRoles: [SectionRole]
    public var backRoles: [SectionRole]
    public var elements: [TextElement]
    /// New sections in the body begin with a scene.
    public var usesScenes: Bool
    /// People, places and dates are real, so the anchor date is not free to move.
    public var isFactual: Bool
    public var memory: Memory
    public var pageLayout: PageLayout
    public var exports: [FileFormat]

    /// Every section that can be added, in the order to list them.
    public var offers: [Offer] {
        frontRoles.map { Offer(role: $0, zone: .front, place: .listed) }
            + bodyRoles.map { Offer(role: $0, zone: .body, place: Self.bodyPlaces[$0] ?? .next) }
            + backRoles.map { Offer(role: $0, zone: .back, place: .listed) }
    }

    /// Where a role belongs in the body, if not simply after the section before it. Also true of a role the
    /// form does not offer, which may have come from another form or another app.
    public static let bodyPlaces: [SectionRole: Offer.Place] = [
        .part: .around, .prologue: .first, .epilogue: .last,
    ]

    /// What ordinary text is in this form: paragraphs in a novel, lines of verse in a book of poems.
    public var usualElement: TextElement { elements.first ?? TextElement(.paragraph, next: .paragraph) }

    public func kind(after kind: BlockKind) -> BlockKind? {
        elements.first { $0.kind == kind }?.next
    }

    /// The form with this name, or a plain one if a newer version invented it.
    public static func named(_ id: FormID) -> ProjectForm {
        if let known = all.first(where: { $0.id == id }) { return known }
        return prose(id, roles: [.chapter, .part])
    }

    public static let all: [ProjectForm] = [
        prose(.novel, roles: [.chapter, .part, .prologue, .epilogue]),
        prose(.novella, roles: [.chapter, .part]),
        prose(.shortStory, roles: [.story]),
        prose(.storyCollection, roles: [.story, .part], memory: .perPiece),
        prose(.memoir, roles: [.chapter, .part, .prologue, .epilogue], factual: true),
        prose(.essays, roles: [.essay, .part], scenes: false, factual: true, memory: .perPiece),
        prose(.narrativeNonfiction, roles: [.chapter, .part, .prologue, .epilogue], factual: true),
        prose(.childrensBook, roles: [.spread, .chapter], scenes: false, layout: .spreads),
        ProjectForm(
            id: .verse, bodyRoles: [.poem, .part], frontRoles: front, backRoles: back,
            elements: [
                .init(.verse, next: .verse), .init(.heading, level: 1, next: .verse),
                .init(.heading, level: 2, next: .verse), .init(.epigraph, next: .verse),
            ]
                + proseElements.filter { $0.kind == .paragraph || $0.kind == .quote },
            usesScenes: false, isFactual: false, memory: .perPiece, pageLayout: .bookPages,
            exports: [.word, .epub, .pdf]
        ),
        ProjectForm(
            id: .screenplay, bodyRoles: [.script, .act], frontRoles: [.titlePage], backRoles: [.notes],
            elements: [
                .init(.sceneHeading, next: .action), .init(.action, next: .action), .init(.cue, next: .dialogue),
                .init(.dialogue, next: .cue), .init(.parenthetical, next: .dialogue),
                .init(.transition, next: .sceneHeading),
            ],
            usesScenes: true, isFactual: false, memory: .shared, pageLayout: .screenplayPages,
            exports: [.pdf, .fountain, .finalDraft]
        ),
        ProjectForm(
            id: .stagePlay, bodyRoles: [.act, .script], frontRoles: [.titlePage, .castList, .epigraph],
            backRoles: [.notes],
            elements: [
                .init(.sceneHeading, next: .stageDirection), .init(.stageDirection, next: .cue),
                .init(.cue, next: .dialogue), .init(.dialogue, next: .cue),
                .init(.parenthetical, next: .dialogue), .init(.heading, level: 1, next: .stageDirection),
            ],
            usesScenes: true, isFactual: false, memory: .shared, pageLayout: .stagePlayPages,
            exports: [.pdf, .word, .fountain]
        ),
    ]

    private static let front: [SectionRole] = [.titlePage, .dedication, .epigraph, .foreword]
    private static let back: [SectionRole] = [.acknowledgements, .notes]
    private static let proseElements: [TextElement] = [
        .init(.paragraph, next: .paragraph), .init(.heading, level: 1, next: .paragraph),
        .init(.heading, level: 2, next: .paragraph), .init(.quote, next: .paragraph),
        .init(.epigraph, next: .paragraph), .init(.letter, next: .letter), .init(.verse, next: .verse),
    ]

    private static func prose(
        _ id: FormID, roles: [SectionRole], scenes: Bool = true, factual: Bool = false,
        memory: Memory = .shared, layout: PageLayout = .bookPages
    ) -> ProjectForm {
        ProjectForm(
            id: id, bodyRoles: roles, frontRoles: front, backRoles: back, elements: proseElements,
            usesScenes: scenes, isFactual: factual, memory: memory, pageLayout: layout,
            exports: [.word, .epub, .pdf]
        )
    }
}
