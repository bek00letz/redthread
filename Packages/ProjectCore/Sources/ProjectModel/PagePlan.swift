public struct PageKind: OpenName {
    public let name: ExactString
    public init(name: ExactString) { self.name = name }

    /// Double spaced, for an editor or a reader with a pencil.
    public static let manuscript: PageKind = "manuscript"
    /// The pages of a printed book.
    public static let book: PageKind = "book"
}

public struct PaperSize: OpenName {
    public let name: ExactString
    public init(name: ExactString) { self.name = name }

    public static let a4: PaperSize = "a4"
    public static let letter: PaperSize = "letter"
    public static let a5: PaperSize = "a5"
    /// 5.5 × 8.5 inches.
    public static let digest: PaperSize = "digest"
}

/// What the author chose for the pages of a project. Nothing in it can keep a project from opening: whatever this version
/// doesn't know stays as it is until the author chooses again.
public struct PagePlan: Hashable, Sendable {
    package private(set) var json: JSON

    package init(json: JSON) { self.json = json }

    public init(kind: PageKind, size: PaperSize?) {
        json = .object(JSONObject())
        choose(kind, size)
    }

    public var kind: PageKind? { self["design"].map(PageKind.init) }
    public var size: PaperSize? { self["size"].map(PaperSize.init) }

    /// Anything else in it stays.
    /// - Parameter size: nil for the usual one of wherever the project is opened.
    public mutating func choose(_ kind: PageKind, _ size: PaperSize?) {
        var fields = if case .object(let known) = json { known } else { JSONObject() }
        fields["design"] = .string(kind.name)
        fields["size"] = size.map { .string($0.name) }
        json = .object(fields)
    }

    private subscript(key: ExactString) -> ExactString? {
        guard case .object(let fields) = json, case .string(let name)? = fields[key] else { return nil }
        return name
    }
}
