import Foundation

/// A piece of text on its way in: typed, pasted, dropped or read from a view.
///
/// Every line but the last ends in a paragraph break, so one line without a break is plain insertion.
public struct Fragment: Hashable, Sendable {
    public struct Line: Hashable, Sendable {
        /// Nil for plain text, which takes on whatever it lands in.
        public var header: BlockHeader?
        /// The whole paragraph was taken, so it may keep its identity if that is free.
        public var isWhole: Bool
        /// A scene begins with this line.
        public var start: SceneStart?
        public var inlines: [Inline]

        public init(
            header: BlockHeader? = nil, isWhole: Bool = false, start: SceneStart? = nil, inlines: [Inline] = []
        ) {
            self.header = header
            self.isWhole = isWhole
            self.start = start
            self.inlines = inlines
        }
    }

    public enum SceneStart: Hashable, Sendable {
        /// Only the break was taken, not the entire scene.
        case partial
        /// The entire scene was taken, so its title and note come along.
        case whole(SceneHeader)
    }

    /// Where the fragment came from. Identities only mean something in that same project.
    public var origin: ProjectID?
    /// The language of the section it came from. Nil for plain text, which takes on what it lands in.
    public var language: LanguageTag?
    public private(set) var lines: [Line]
    /// The labels its scenes have. In their own project the list there counts.
    package var labels: [SceneLabel]
    /// Passages of decisions that were cut out with these words.
    package var passages: [CutPassage] = []

    public init(
        origin: ProjectID? = nil, language: LanguageTag? = nil, lines: [Line], labels: [SceneLabel] = []
    ) {
        self.origin = origin
        self.language = language
        self.labels = labels
        // The first line joins the text it lands in, so it cannot start a scene.
        // Cutting, copying or moving entire scenes has its own operations.
        var lines = lines.isEmpty ? [Line()] : lines
        lines[0].start = nil
        self.lines = lines
    }

    public init(plain text: String, marks: Marks = .none) {
        self.init(lines: ParagraphBreak.split(text).map { piece in
            Line(inlines: piece.isEmpty ? [] : [.text(ExactString(piece), marks)])
        })
    }

    public static let nothing = Fragment(plain: "")
    public static let paragraphBreak = Fragment(plain: "\n")

    /// The pictures whose files must come along when this lands in another project.
    public var assets: Set<AssetName> {
        var found: Set<AssetName> = []
        for line in lines { line.inlines.collectAssets(into: &found) }
        return found
    }

    /// The same words with other files for some of the pictures, also for those in notes and captions.
    public func showing(_ others: [AssetName: AssetName]) -> Fragment {
        if others.isEmpty { return self }
        var result = self
        for index in lines.indices { result.lines[index].inlines = lines[index].inlines.showing(others) }
        return result
    }

    /// Plain text brings no identity, so nothing has to be checked for repeats.
    package var bringsIdentities: Bool {
        lines.contains { $0.header != nil || $0.start != nil || $0.inlines.contains(where: \.isElement) }
    }

    package mutating func changeLabels(_ change: (inout [LabelID]) -> Void) {
        for index in lines.indices {
            guard case .whole(var header)? = lines[index].start else { continue }
            header.changeLabels(change)
            lines[index].start = .whole(header)
        }
    }

    package var wholeScenes: Set<SceneID> {
        Set(lines.compactMap { line -> SceneID? in
            guard case .whole(let header)? = line.start else { return nil }
            return header.id
        })
    }
}

extension [Inline] {
    fileprivate func showing(_ others: [AssetName: AssetName]) -> [Inline] {
        func inside(_ blocks: [TextBlock]) -> [TextBlock] { blocks.map { TextBlock(header: $0.header, inlines: $0.inlines.showing(others)) } }
        return map { inline in
            switch inline {
            case .text, .unknown: return inline
            case .footnote(let note): return .footnote(Footnote(id: note.id, content: inside(note.content), extras: note.extras))
            case .picture(var picture):
                picture.asset = others[picture.asset] ?? picture.asset
                picture.caption = inside(picture.caption)
                return .picture(picture)
            }
        }
    }

    package func collectAssets(into found: inout Set<AssetName>) {
        for inline in self {
            switch inline {
            case .text, .unknown: break
            case .footnote(let footnote):
                for block in footnote.content { block.inlines.collectAssets(into: &found) }
            case .picture(let picture):
                found.insert(picture.asset)
                for block in picture.caption { block.inlines.collectAssets(into: &found) }
            }
        }
    }
}

// MARK: - Storage, for the clipboard

extension Fragment: Storable {
    public init(json: JSON, place: String) throws {
        var fields = try FieldReader(json, place: place)
        let origin: ProjectID? = try fields.identity("origin")
        let language: LanguageTag? = try fields.name("language")
        let lines: [Line] = try fields.list("lines")
        self.init(origin: origin, language: language, lines: lines, labels: try fields.list("labels"))
        passages = try fields.list("passages")
    }

    public var json: JSON {
        var fields = FieldWriter()
        fields.set("origin", origin)
        fields.set("language", name: language)
        fields.set("lines", lines)
        fields.set("labels", labels)
        fields.set("passages", passages)
        return fields.finish(JSONObject())
    }
}

extension Fragment.Line: Storable {
    public init(json: JSON, place: String) throws {
        var fields = try FieldReader(json, place: place)
        var header: BlockHeader?
        var inlines: [Inline] = []
        if let block = fields.value("block") {
            let whole = try TextBlock(json: block, place: "\(place).block")
            header = whole.header
            inlines = whole.inlines
        } else {
            inlines = try fields.list("content")
        }
        var start: Fragment.SceneStart?
        if let scene = fields.value("scene") {
            var sceneFields = try FieldReader(scene, place: "\(place).scene")
            let absorbed: [SceneRecord] = try sceneFields.list("joined")
            let record: SceneRecord? = try sceneFields.value("record").map {
                try SceneRecord(json: $0, place: "\(place).scene.record")
            }
            start = record.map { .whole(SceneHeader(record: $0, absorbed: absorbed)) } ?? .partial
        }
        let isWhole = fields.value("whole") == .bool(true)
        self.init(header: header, isWhole: isWhole, start: start, inlines: inlines)
    }

    public var json: JSON {
        var fields = FieldWriter()
        if let header {
            fields.set("block", TextBlock(header: header, inlines: inlines).json)
        } else {
            fields.set("content", inlines)
        }
        if isWhole { fields.set("whole", .bool(true)) }
        switch start {
        case nil: break
        case .partial?: fields.set("scene", .object(JSONObject()))
        case .whole(let scene)?:
            var sceneFields = FieldWriter()
            sceneFields.set("record", scene.record.json)
            sceneFields.set("joined", scene.absorbed)
            fields.set("scene", sceneFields.finish(JSONObject()))
        }
        return fields.finish(JSONObject())
    }
}
