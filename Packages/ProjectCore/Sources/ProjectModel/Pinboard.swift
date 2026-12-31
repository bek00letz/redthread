import Foundation

public enum PinSubject {}
public enum PinThreadSubject {}
public typealias PinID = Identity<PinSubject>
public typealias PinThreadID = Identity<PinThreadSubject>

/// The place where things come in from outside: pictures, clippings, PDFs, links and notes, arranged by hand.
///
/// Everything on it was put there by the author. Nothing the app concludes is ever added, and nothing on it is read as
/// the story: it is no text of the book, so it isn't counted, renamed, searched for people or exported.
public struct Pinboard: Hashable, Sendable {
    /// From the back to the front.
    public package(set) var pins: [Pin]
    public package(set) var threads: [PinThread]
    public package(set) var extras: JSONObject

    package init(pins: [Pin] = [], threads: [PinThread] = [], extras: JSONObject = JSONObject()) {
        self.pins = pins
        self.threads = threads
        self.extras = extras
    }

    public var isEmpty: Bool { pins.isEmpty && threads.isEmpty && extras.isEmpty }

    public func pin(_ id: PinID) -> Pin? { pins.first { $0.id == id } }

    /// The files of the pictures and PDFs on it.
    public var assets: Set<AssetName> { Set(pins.compactMap(\.shows.asset)) }

    var identities: [UUID] { pins.map(\.id.uuid) + threads.map(\.id.uuid) }
}

/// The upper left corner of something on the board, in points at full size. They grow to the right and down.
public struct PinPlace: Hashable, Sendable {
    public let x: Double
    public let y: Double
    package var extras = JSONObject()

    /// Hundredths are finer than anything that can be seen, and keep the file short.
    public init(x: Double, y: Double) {
        self.x = hundredths(x)
        self.y = hundredths(y)
    }
}

public struct PinSize: Hashable, Sendable {
    public let width: Double
    public let height: Double
    package var extras = JSONObject()

    public init(width: Double, height: Double) {
        self.width = max(0, hundredths(width))
        self.height = max(0, hundredths(height))
    }
}

/// What can't be a place, such as a division by nothing, never reaches the file.
private func hundredths(_ value: Double) -> Double {
    guard value.isFinite else { return 0 }
    return (min(max(value, -1e9), 1e9) * 100).rounded() / 100 + 0
}

/// One thing on the board.
public struct Pin: Hashable, Sendable, Identifiable {
    public enum Content: Hashable, Sendable {
        /// `name` is for whoever can't see it.
        case picture(AssetName, name: ExactString = "")
        /// `page` is the one that shows, counted from 1.
        case pdf(AssetName, page: Int = 1, name: ExactString = "")
        case note(ExactString)
        /// `source` is where the words are from, as the author sees it.
        case clipping(ExactString, source: ExactString = "")
        case link(address: ExactString, title: ExactString = "")
        /// From a newer version. It is kept as it is and shown as a plain mark.
        case unknown(JSON)

        public var asset: AssetName? {
            switch self {
            case .picture(let asset, _), .pdf(let asset, _, _): asset
            case .note, .clipping, .link, .unknown: nil
            }
        }
    }

    /// Who or what it belongs to.
    package enum Owner: Hashable, Sendable {
        case subject(Subject)
        /// From a newer version.
        case unknown(JSON)
    }

    public package(set) var id: PinID
    public var at: PinPlace
    /// Nil where the program that shows it chooses.
    public var size: PinSize?
    public var shows: Content {
        // What is known only of the old content says nothing about the new one.
        didSet { if !shows.isSameKind(as: oldValue) { contentExtras = JSONObject() } }
    }
    package var contentExtras: JSONObject
    /// As the author said it. Somebody who was since joined to another leads there, and somebody who is gone leads
    /// nowhere. `Project.belongings` says what each comes to.
    package var owners: [Owner]
    package var extras: JSONObject

    package init(
        id: PinID, at: PinPlace, size: PinSize? = nil, shows: Content, contentExtras: JSONObject = JSONObject(),
        owners: [Owner] = [], extras: JSONObject = JSONObject()
    ) {
        self.id = id
        self.at = at
        self.size = size
        self.shows = shows
        self.contentExtras = contentExtras
        self.owners = owners
        self.extras = extras
    }

    package var subjects: [Subject] { owners.compactMap { if case .subject(let subject) = $0 { subject } else { nil } } }
}

extension Pin.Content {
    fileprivate func isSameKind(as other: Pin.Content) -> Bool {
        switch (self, other) {
        case (.picture, .picture), (.pdf, .pdf), (.note, .note), (.clipping, .clipping), (.link, .link): true
        default: false
        }
    }
}

/// A thread the author tied between two pins.
public struct PinThread: Hashable, Sendable, Identifiable {
    public package(set) var id: PinThreadID
    public package(set) var from: PinID
    public package(set) var to: PinID
    public var label: ExactString
    package var extras: JSONObject

    package init(id: PinThreadID, from: PinID, to: PinID, label: ExactString = "", extras: JSONObject = JSONObject()) {
        self.id = id
        self.from = from
        self.to = to
        self.label = label
        self.extras = extras
    }

    func ties(_ one: PinID, _ other: PinID) -> Bool { from == one && to == other || from == other && to == one }
}

// MARK: - Storage

extension Pinboard: Storable {
    public init(json: JSON, place: String) throws {
        var fields = try FieldReader(json, place: place)
        pins = try fields.list("pins")
        threads = try fields.list("threads")
        extras = fields.rest
    }

    /// The pins are written also when there are none: an empty board is something else than none.
    public var json: JSON {
        var fields = FieldWriter()
        fields.set("pins", .array(pins.map(\.json)))
        fields.set("threads", threads)
        return fields.finish(extras)
    }
}

extension Pin: Storable {
    public init(json: JSON, place: String) throws {
        var fields = try FieldReader(json, place: place)
        id = try fields.requiredIdentity("id")
        guard let at = fields.value("at") else { throw FormatError(place: "\(place).at", reason: "is missing") }
        self.at = try PinPlace(json: at, place: "\(place).at")
        size = try fields.value("size").map { try PinSize(json: $0, place: "\(place).size") }
        (shows, contentExtras) = Content.read(fields.value("shows") ?? .null)
        owners = try fields.values("belongsTo").map { json in
            (try? Subject(json: json, place: place)).map(Owner.subject) ?? .unknown(json)
        }
        extras = fields.rest
    }

    public var json: JSON {
        var fields = FieldWriter()
        fields.set("id", id)
        fields.set("at", at.json)
        fields.set("size", size?.json)
        let content = shows.json(with: contentExtras)
        if content != .null { fields.set("shows", content) }
        if !owners.isEmpty {
            fields.set("belongsTo", .array(owners.map { owner in
                switch owner {
                case .subject(let subject): subject.json
                case .unknown(let json): json
                }
            }))
        }
        return fields.finish(extras)
    }
}

extension Pin.Content {
    /// Anything this version can't show stays exactly as it is, and costs the author nothing else on the board.
    fileprivate static func read(_ json: JSON) -> (Pin.Content, JSONObject) {
        (try? known(json)) ?? (.unknown(json), JSONObject())
    }

    private static func known(_ json: JSON) throws -> (Pin.Content, JSONObject)? {
        var fields = try FieldReader(json, place: "shows")
        func asset(_ fields: inout FieldReader) throws -> AssetName? { AssetName(try fields.requiredText("asset").string) }
        let content: Pin.Content
        switch try fields.requiredText("type").string {
        case "picture":
            guard let asset = try asset(&fields) else { return nil }
            content = .picture(asset, name: try fields.text("name") ?? "")
        case "pdf":
            guard let asset = try asset(&fields) else { return nil }
            let page = try fields.integer("page") ?? 1
            if page < 1 { return nil }
            content = .pdf(asset, page: page, name: try fields.text("name") ?? "")
        case "note": content = .note(try fields.text("text") ?? "")
        case "clipping": content = .clipping(try fields.text("text") ?? "", source: try fields.text("source") ?? "")
        case "link": content = .link(address: try fields.requiredText("address"), title: try fields.text("title") ?? "")
        default: return nil
        }
        return (content, fields.rest)
    }

    fileprivate func json(with extras: JSONObject) -> JSON {
        var fields = FieldWriter()
        switch self {
        case .picture(let asset, let name):
            fields.set("type", "picture")
            fields.set("asset", .string(ExactString("\(asset)")))
            fields.set("name", text: name)
        case .pdf(let asset, let page, let name):
            fields.set("type", "pdf")
            fields.set("asset", .string(ExactString("\(asset)")))
            fields.set("page", .integer(page))
            fields.set("name", text: name)
        case .note(let text):
            fields.set("type", "note")
            fields.set("text", text: text)
        case .clipping(let text, let source):
            fields.set("type", "clipping")
            fields.set("text", text: text)
            fields.set("source", text: source)
        case .link(let address, let title):
            fields.set("type", "link")
            fields.set("address", .string(address))
            fields.set("title", text: title)
        case .unknown(let json): return json
        }
        return fields.finish(extras)
    }
}

extension PinThread: Storable {
    public init(json: JSON, place: String) throws {
        var fields = try FieldReader(json, place: place)
        id = try fields.requiredIdentity("id")
        from = try fields.requiredIdentity("from")
        to = try fields.requiredIdentity("to")
        label = try fields.text("label") ?? ""
        extras = fields.rest
    }

    public var json: JSON {
        var fields = FieldWriter()
        fields.set("id", id)
        fields.set("from", from)
        fields.set("to", to)
        fields.set("label", text: label)
        return fields.finish(extras)
    }
}

extension PinPlace: Storable {
    public init(json: JSON, place: String) throws {
        var fields = try FieldReader(json, place: place)
        x = try fields.decimal("x")
        y = try fields.decimal("y")
        extras = fields.rest
    }

    public var json: JSON {
        var fields = FieldWriter()
        fields.set("x", .decimal(x))
        fields.set("y", .decimal(y))
        return fields.finish(extras)
    }
}

extension PinSize: Storable {
    public init(json: JSON, place: String) throws {
        var fields = try FieldReader(json, place: place)
        width = try fields.decimal("width")
        height = try fields.decimal("height")
        extras = fields.rest
    }

    public var json: JSON {
        var fields = FieldWriter()
        fields.set("width", .decimal(width))
        fields.set("height", .decimal(height))
        return fields.finish(extras)
    }
}

extension JSON {
    /// The shortest number that reads back as the same one. Whole ones have no point.
    fileprivate static func decimal(_ value: Double) -> JSON {
        Int(exactly: value).map(JSON.integer) ?? .number(ExactString("\(value)"))
    }
}

extension FieldReader {
    fileprivate mutating func decimal(_ key: ExactString) throws -> Double {
        guard case .number(let number)? = value(key), let value = Double(number.string), value.isFinite else {
            throw FormatError(place: "\(place).\(key)", reason: "expected a number")
        }
        // Minus nothing is nothing.
        return value + 0
    }
}

// MARK: - Repair

extension Pinboard {
    /// The board with every identity used once. The first to have one keeps it, and its threads follow it to a new one.
    /// - Returns: also the ones that were replaced.
    package func claimed(_ claims: inout IdentityClaims, _ ids: inout IdentityMaker) -> (board: Pinboard, replaced: [UUID]) {
        var board = self, replaced: [UUID] = [], now: [PinID: PinID] = [:]
        for index in pins.indices {
            let old = pins[index].id, new = claims.keepOrReplace(old, &ids)
            if new != old { replaced.append(old.uuid) }
            if now[old] == nil { now[old] = new }
            board.pins[index].id = new
        }
        for index in threads.indices {
            let old = threads[index].id, new = claims.keepOrReplace(old, &ids)
            if new != old { replaced.append(old.uuid) }
            board.threads[index].id = new
            board.threads[index].from = now[threads[index].from] ?? threads[index].from
            board.threads[index].to = now[threads[index].to] ?? threads[index].to
        }
        return (board, replaced)
    }
}
