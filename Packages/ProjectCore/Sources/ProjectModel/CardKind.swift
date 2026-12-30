import Foundation

/// The name of an icon. One this version cannot draw is kept, and shown as a plain mark.
public struct IconName: OpenName {
    public let name: ExactString
    public init(name: ExactString) { self.name = name }
}

/// The author's one choice of colour. The light and dark variants are worked out when it is shown.
public enum KindColor: Hashable, Sendable {
    /// An entry in the app's set of pastels, by name.
    case palette(ExactString)
    /// A colour of the author's own.
    case custom(CustomColor)
    /// A choice written by a newer version.
    case unknown(JSON)

    public struct CustomColor: Hashable, Sendable, CustomStringConvertible {
        public var red: UInt8
        public var green: UInt8
        public var blue: UInt8

        public init(red: UInt8, green: UInt8, blue: UInt8) {
            self.red = red
            self.green = green
            self.blue = blue
        }

        /// "#RRGGBB" in sRGB, in upper case, which is the only way it is written.
        public init?(_ string: String) {
            let digits = Array(string.utf8)
            guard digits.count == 7, digits[0] == UInt8(ascii: "#"),
                  digits.dropFirst().allSatisfy({ (0x30...0x39).contains($0) || (0x41...0x46).contains($0) }),
                  let value = UInt32(string.dropFirst(), radix: 16)
            else { return nil }
            red = UInt8(value >> 16)
            green = UInt8((value >> 8) & 0xFF)
            blue = UInt8(value & 0xFF)
        }

        public var description: String {
            "#" + [red, green, blue].map { value in
                let digits = String(value, radix: 16, uppercase: true)
                return digits.count == 1 ? "0" + digits : digits
            }.joined()
        }
    }
}

/// What a card on the board is: a person, a place, an open question, or anything the author adds.
/// The colour belongs here and nowhere else, so changing it changes every card of the kind.
public struct CardKind: Hashable, Sendable, Identifiable {
    public package(set) var id: KindID
    public var name: ExactString
    public var icon: IconName
    public var color: KindColor
    /// Kinds that were removed in favour of this one. Anything still naming them leads here.
    public package(set) var replaces: [KindID]
    public var extras: JSONObject

    public init(
        id: KindID, name: ExactString, icon: IconName, color: KindColor,
        replaces: [KindID] = [], extras: JSONObject = JSONObject()
    ) {
        self.id = id
        self.name = name
        self.icon = icon
        self.color = color
        self.replaces = replaces
        self.extras = extras
    }
}

/// What the reading of the text says something is. The list stays open.
public struct Finding: OpenName {
    public let name: ExactString
    public init(name: ExactString) { self.name = name }

    public static let person: Finding = "person"
    public static let place: Finding = "place"
    public static let openQuestion: Finding = "open-question"
}

/// Which kind a finding is given until the author says otherwise.
public struct FindingRule: Hashable, Sendable {
    public var finding: Finding
    public var kind: KindID
    public var extras: JSONObject

    public init(finding: Finding, kind: KindID, extras: JSONObject = JSONObject()) {
        self.finding = finding
        self.kind = kind
        self.extras = extras
    }
}

/// Where a new project's kinds come from. A project owns its copy from then on.
package enum StartingKinds {
    private static let rows: [(finding: Finding, name: ExactString, icon: IconName, color: ExactString)] = [
        (.person, "Person", "person", "lavender"),
        (.place, "Place", "mappin.and.ellipse", "pistachio"),
        (.openQuestion, "Open question", "questionmark", "butter"),
    ]

    package static func make(for project: ProjectID) -> (kinds: [CardKind], rules: [FindingRule]) {
        var kinds: [CardKind] = [], rules: [FindingRule] = []
        for (index, row) in rows.enumerated() {
            let id = KindID(project.uuid.derived(UInt8(0x20 + index)))
            kinds.append(CardKind(id: id, name: row.name, icon: row.icon, color: .palette(row.color)))
            rules.append(FindingRule(finding: row.finding, kind: id))
        }
        return (kinds, rules)
    }
}

// MARK: - Storage

extension KindColor: Storable {
    public init(json: JSON, place: String) throws {
        guard case .object(let object) = json, object.members.count == 1 else {
            self = .unknown(json)
            return
        }
        switch (object["palette"], object["custom"]) {
        case (.string(let name)?, nil): self = .palette(name)
        case (nil, .string(let value)?): self = CustomColor(value.string).map(KindColor.custom) ?? .unknown(json)
        default: self = .unknown(json)
        }
    }

    public var json: JSON {
        var object = JSONObject()
        switch self {
        case .palette(let name): object["palette"] = .string(name)
        case .custom(let color): object["custom"] = .string(ExactString(color.description))
        case .unknown(let json): return json
        }
        return .object(object)
    }
}

extension CardKind: Storable {
    public init(json: JSON, place: String) throws {
        var fields = try FieldReader(json, place: place)
        id = try fields.requiredIdentity("id")
        name = try fields.text("name") ?? ""
        icon = try fields.name("icon") ?? ""
        color = try KindColor(json: fields.value("color") ?? .null, place: "\(place).color")
        replaces = try fields.values("replaces").map { value in
            guard case .string(let text) = value, let id = KindID(text.string) else {
                throw FormatError(place: "\(place).replaces", reason: "is not an identity")
            }
            return id
        }
        extras = fields.rest
    }

    public var json: JSON {
        var fields = FieldWriter()
        fields.set("id", id)
        fields.set("name", text: name)
        fields.set("icon", text: icon.name)
        if color != .unknown(.null) { fields.set("color", color.json) }
        if !replaces.isEmpty {
            fields.set("replaces", .array(replaces.map { .string(ExactString($0.description)) }))
        }
        return fields.finish(extras)
    }
}

extension FindingRule: Storable {
    public init(json: JSON, place: String) throws {
        var fields = try FieldReader(json, place: place)
        finding = Finding(name: try fields.requiredText("finding"))
        kind = try fields.requiredIdentity("kind")
        extras = fields.rest
    }

    public var json: JSON {
        var fields = FieldWriter()
        fields.set("finding", name: finding)
        fields.set("kind", kind)
        return fields.finish(extras)
    }
}
