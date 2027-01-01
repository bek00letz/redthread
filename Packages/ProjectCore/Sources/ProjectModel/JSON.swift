import Foundation

/// JSON that survives a round trip exactly: member order, text and the spelling of numbers are kept.
/// Foundation's decoder rounds large numbers and forgets order, which would alter data a newer version wrote.
public enum JSON: Hashable, Sendable {
    case null
    case bool(Bool)
    case number(ExactString)
    case string(ExactString)
    case array([JSON])
    case object(JSONObject)

    package static func integer(_ value: Int) -> JSON { .number(ExactString(String(value))) }
}

extension JSON: ExpressibleByStringLiteral, ExpressibleByArrayLiteral {
    public init(stringLiteral value: String) { self = .string(ExactString(value)) }
    public init(arrayLiteral elements: JSON...) { self = .array(elements) }
}

public struct JSONObject: Hashable, Sendable {
    public struct Member: Hashable, Sendable {
        public var key: ExactString
        public var value: JSON

        public init(key: ExactString, value: JSON) {
            self.key = key
            self.value = value
        }
    }

    public private(set) var members: [Member]

    public init() {
        members = []
    }

    package init(uncheckedMembers: [Member]) {
        members = uncheckedMembers
    }

    public var isEmpty: Bool { members.isEmpty }

    public subscript(key: ExactString) -> JSON? {
        get { members.first { $0.key == key }?.value }
        set {
            let index = members.firstIndex { $0.key == key }
            switch (index, newValue) {
            case (let index?, let value?): members[index].value = value
            case (let index?, nil): members.remove(at: index)
            case (nil, let value?): members.append(Member(key: key, value: value))
            case (nil, nil): break
            }
        }
    }

    package mutating func take(_ key: ExactString) -> JSON? {
        guard let index = members.firstIndex(where: { $0.key == key }) else { return nil }
        return members.remove(at: index).value
    }

    /// Adds data this version did not understand after the members it did.
    package mutating func append(_ extras: JSONObject) {
        for member in extras.members where self[member.key] == nil {
            members.append(member)
        }
    }
}

public struct JSONError: Error, Equatable, Sendable, CustomStringConvertible {
    public let offset: Int
    public let reason: String

    public var description: String { "\(reason) at byte \(offset)" }
}

// MARK: - Reading

extension JSON {
    public init(data: Data) throws {
        let bytes = [UInt8](data)
        guard String(validating: bytes, as: UTF8.self) != nil else {
            throw JSONError(offset: 0, reason: "The file is not valid UTF-8 text")
        }
        var parser = JSONParser(bytes: bytes)
        self = try parser.parseDocument()
    }
}

private struct JSONParser {
    let bytes: [UInt8]
    var position = 0
    var depth = 0

    init(bytes: [UInt8]) {
        self.bytes = bytes
    }

    func failure(_ reason: String) -> JSONError {
        JSONError(offset: position, reason: reason)
    }

    var current: UInt8? { position < bytes.count ? bytes[position] : nil }

    mutating func skipSpace() {
        while let byte = current, byte == 0x20 || byte == 0x0A || byte == 0x0D || byte == 0x09 {
            position += 1
        }
    }

    mutating func parseDocument() throws -> JSON {
        let value = try parseValue()
        skipSpace()
        guard position == bytes.count else { throw failure("Unexpected data after the end") }
        return value
    }

    mutating func expect(_ byte: UInt8) throws {
        guard current == byte else {
            throw failure("Expected \(String(UnicodeScalar(byte)))")
        }
        position += 1
    }

    mutating func parseValue() throws -> JSON {
        skipSpace()
        guard let byte = current else { throw failure("The file ends too early") }
        switch byte {
        case UInt8(ascii: "{"): return try nested { try $0.parseObject() }
        case UInt8(ascii: "["): return try nested { try $0.parseArray() }
        case UInt8(ascii: "\""): return .string(ExactString(try parseString()))
        case UInt8(ascii: "t"): return try parseWord("true", .bool(true))
        case UInt8(ascii: "f"): return try parseWord("false", .bool(false))
        case UInt8(ascii: "n"): return try parseWord("null", .null)
        default: return .number(ExactString(try parseNumber()))
        }
    }

    mutating func nested(_ body: (inout JSONParser) throws -> JSON) throws -> JSON {
        guard depth < 200 else { throw failure("Too deeply nested") }
        depth += 1
        defer { depth -= 1 }
        return try body(&self)
    }

    mutating func parseWord(_ word: String, _ value: JSON) throws -> JSON {
        for byte in word.utf8 { try expect(byte) }
        return value
    }

    mutating func parseObject() throws -> JSON {
        try expect(UInt8(ascii: "{"))
        var members: [JSONObject.Member] = []
        var keys: Set<ExactString> = []
        skipSpace()
        if current == UInt8(ascii: "}") {
            position += 1
            return .object(JSONObject())
        }
        while true {
            skipSpace()
            let key = ExactString(try parseString())
            guard keys.insert(key).inserted else { throw failure("The name \(key) appears twice") }
            skipSpace()
            try expect(UInt8(ascii: ":"))
            members.append(.init(key: key, value: try parseValue()))
            skipSpace()
            if current == UInt8(ascii: ",") {
                position += 1
            } else {
                try expect(UInt8(ascii: "}"))
                return .object(JSONObject(uncheckedMembers: members))
            }
        }
    }

    mutating func parseArray() throws -> JSON {
        try expect(UInt8(ascii: "["))
        var values: [JSON] = []
        skipSpace()
        if current == UInt8(ascii: "]") {
            position += 1
            return .array([])
        }
        while true {
            values.append(try parseValue())
            skipSpace()
            if current == UInt8(ascii: ",") {
                position += 1
            } else {
                try expect(UInt8(ascii: "]"))
                return .array(values)
            }
        }
    }

    mutating func parseNumber() throws -> String {
        let start = position
        if current == UInt8(ascii: "-") { position += 1 }
        if current == UInt8(ascii: "0") {
            position += 1
        } else {
            try parseDigits()
        }
        if current == UInt8(ascii: ".") {
            position += 1
            try parseDigits()
        }
        if current == UInt8(ascii: "e") || current == UInt8(ascii: "E") {
            position += 1
            if current == UInt8(ascii: "+") || current == UInt8(ascii: "-") { position += 1 }
            try parseDigits()
        }
        return String(decoding: bytes[start..<position], as: UTF8.self)
    }

    mutating func parseDigits() throws {
        let start = position
        while let byte = current, (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) { position += 1 }
        guard position > start else { throw failure("Unexpected character") }
    }

    mutating func parseString() throws -> String {
        try expect(UInt8(ascii: "\""))
        var output: [UInt8] = []
        while let byte = current {
            position += 1
            switch byte {
            case UInt8(ascii: "\""):
                return String(decoding: output, as: UTF8.self)
            case UInt8(ascii: "\\"):
                output.append(contentsOf: try parseEscape())
            case 0..<0x20:
                throw failure("Unescaped control character")
            default:
                output.append(byte)
            }
        }
        throw failure("Text without an end")
    }

    mutating func parseEscape() throws -> [UInt8] {
        guard let byte = current else { throw failure("The file ends too early") }
        position += 1
        switch byte {
        case UInt8(ascii: "\""), UInt8(ascii: "\\"), UInt8(ascii: "/"): return [byte]
        case UInt8(ascii: "b"): return [0x08]
        case UInt8(ascii: "f"): return [0x0C]
        case UInt8(ascii: "n"): return [0x0A]
        case UInt8(ascii: "r"): return [0x0D]
        case UInt8(ascii: "t"): return [0x09]
        case UInt8(ascii: "u"):
            var value = try parseHex()
            if (0xD800..<0xDC00).contains(value) {
                try expect(UInt8(ascii: "\\"))
                try expect(UInt8(ascii: "u"))
                let low = try parseHex()
                guard (0xDC00..<0xE000).contains(low) else { throw failure("Half a character") }
                value = 0x10000 + ((value - 0xD800) << 10) + (low - 0xDC00)
            }
            guard let scalar = Unicode.Scalar(value) else { throw failure("Half a character") }
            return Array(String(Character(scalar)).utf8)
        default:
            throw failure("Unknown escape")
        }
    }

    mutating func parseHex() throws -> UInt32 {
        var value: UInt32 = 0
        for _ in 0..<4 {
            guard let byte = current, let digit = Character(UnicodeScalar(byte)).hexDigitValue else {
                throw failure("Expected four hexadecimal digits")
            }
            value = value * 16 + UInt32(digit)
            position += 1
        }
        return value
    }
}

// MARK: - Writing

extension JSON {
    /// The same value always gives the same bytes. Laid out over lines so a person can read the file.
    public var data: Data {
        var output: [UInt8] = []
        write(to: &output, indent: 0)
        output.append(0x0A)
        return Data(output)
    }

    private var isSimple: Bool {
        switch self {
        case .null, .bool, .number, .string: true
        case .array(let values): values.isEmpty
        case .object(let object): object.isEmpty
        }
    }

    private func write(to output: inout [UInt8], indent: Int) {
        switch self {
        case .null: output.append(contentsOf: "null".utf8)
        case .bool(let value): output.append(contentsOf: (value ? "true" : "false").utf8)
        case .number(let value): output.append(contentsOf: value.string.utf8)
        case .string(let value): JSON.write(value, to: &output)
        case .array(let values):
            JSON.writeList(
                values, open: "[", close: "]", simple: values.allSatisfy(\.isSimple),
                to: &output, indent: indent
            ) { value, output, indent in
                value.write(to: &output, indent: indent)
            }
        case .object(let object):
            JSON.writeList(
                object.members, open: "{", close: "}", simple: object.members.allSatisfy(\.value.isSimple),
                to: &output, indent: indent
            ) { member, output, indent in
                JSON.write(member.key, to: &output)
                output.append(contentsOf: ": ".utf8)
                member.value.write(to: &output, indent: indent)
            }
        }
    }

    private static func writeList<Item>(
        _ items: [Item], open: String, close: String, simple: Bool,
        to output: inout [UInt8], indent: Int,
        write: (Item, inout [UInt8], Int) -> Void
    ) {
        output.append(contentsOf: open.utf8)
        for (index, item) in items.enumerated() {
            if index > 0 { output.append(contentsOf: (simple ? ", " : ",").utf8) }
            if !simple { newLine(&output, indent + 1) }
            write(item, &output, indent + 1)
        }
        if !simple { newLine(&output, indent) }
        output.append(contentsOf: close.utf8)
    }

    private static func newLine(_ output: inout [UInt8], _ indent: Int) {
        output.append(0x0A)
        output.append(contentsOf: repeatElement(0x20, count: indent))
    }

    private static func write(_ text: ExactString, to output: inout [UInt8]) {
        output.append(UInt8(ascii: "\""))
        for byte in text.string.utf8 {
            switch byte {
            case UInt8(ascii: "\""): output.append(contentsOf: "\\\"".utf8)
            case UInt8(ascii: "\\"): output.append(contentsOf: "\\\\".utf8)
            case 0x0A: output.append(contentsOf: "\\n".utf8)
            case 0x0D: output.append(contentsOf: "\\r".utf8)
            case 0x09: output.append(contentsOf: "\\t".utf8)
            case 0..<0x20:
                let hex = String(byte, radix: 16)
                output.append(contentsOf: ("\\u" + String(repeating: "0", count: 4 - hex.count) + hex).utf8)
            default: output.append(byte)
            }
        }
        output.append(UInt8(ascii: "\""))
    }
}

// MARK: - Known fields and the rest

public struct FormatError: Error, Equatable, Sendable, CustomStringConvertible {
    public let place: String
    public let reason: String

    package init(place: String, reason: String) {
        self.place = place
        self.reason = reason
    }

    public var description: String { "\(place): \(reason)" }
}

/// Anything stored in a project file. What a type does not recognise goes into its `extras`.
public protocol Storable {
    init(json: JSON, place: String) throws
    var json: JSON { get }
}

/// Takes known fields out of an object. Whatever is left was written by something newer.
package struct FieldReader {
    package private(set) var rest: JSONObject
    package let place: String

    package init(_ json: JSON, place: String) throws {
        guard case .object(let object) = json else {
            throw FormatError(place: place, reason: "expected an object")
        }
        rest = object
        self.place = place
    }

    private func failure(_ key: ExactString, _ reason: String) -> FormatError {
        FormatError(place: "\(place).\(key)", reason: reason)
    }

    package mutating func value(_ key: ExactString) -> JSON? {
        let value = rest.take(key)
        return value == .null ? nil : value
    }

    package mutating func text(_ key: ExactString) throws -> ExactString? {
        switch value(key) {
        case nil: return nil
        case .string(let text): return text
        default: throw failure(key, "expected text")
        }
    }

    package mutating func requiredText(_ key: ExactString) throws -> ExactString {
        guard let text = try text(key) else { throw failure(key, "is missing") }
        return text
    }

    package mutating func name<Name: OpenName>(_ key: ExactString) throws -> Name? {
        try text(key).map(Name.init(name:))
    }

    package mutating func flag(_ key: ExactString) throws -> Bool? {
        switch value(key) {
        case nil: return nil
        case .bool(let flag): return flag
        default: throw failure(key, "expected true or false")
        }
    }

    package mutating func integer(_ key: ExactString) throws -> Int? {
        switch value(key) {
        case nil: return nil
        case .number(let number):
            guard let integer = Int(number.string) else { throw failure(key, "expected a whole number") }
            return integer
        default: throw failure(key, "expected a whole number")
        }
    }

    package mutating func identity<Subject>(_ key: ExactString) throws -> Identity<Subject>? {
        guard let text = try text(key) else { return nil }
        guard let identity = Identity<Subject>(text.string) else { throw failure(key, "is not an identity") }
        return identity
    }

    package mutating func requiredIdentity<Subject>(_ key: ExactString) throws -> Identity<Subject> {
        guard let identity: Identity<Subject> = try identity(key) else { throw failure(key, "is missing") }
        return identity
    }

    package mutating func identities<Subject>(_ key: ExactString) throws -> [Identity<Subject>] {
        try texts(key).map { text in
            guard let identity = Identity<Subject>(text.string) else { throw failure(key, "is not an identity") }
            return identity
        }
    }

    package mutating func texts(_ key: ExactString) throws -> [ExactString] {
        try values(key).map { value in
            guard case .string(let text) = value else { throw failure(key, "expected text") }
            return text
        }
    }

    package mutating func values(_ key: ExactString) throws -> [JSON] {
        switch value(key) {
        case nil: return []
        case .array(let values): return values
        default: throw failure(key, "expected a list")
        }
    }

    package mutating func list<Item: Storable>(_ key: ExactString, of type: Item.Type = Item.self) throws -> [Item] {
        try values(key).enumerated().map { index, json in
            try Item(json: json, place: "\(place).\(key)[\(index)]")
        }
    }
}

/// Builds an object in a fixed order and leaves out whatever is empty.
package struct FieldWriter {
    private var object = JSONObject()

    package init() {}

    package mutating func set(_ key: ExactString, _ value: JSON?) {
        if let value { object[key] = value }
    }

    package mutating func set(_ key: ExactString, text: ExactString?) {
        if let text, !text.isEmpty { object[key] = .string(text) }
    }

    package mutating func set<Name: OpenName>(_ key: ExactString, name: Name?) {
        if let name { object[key] = .string(name.name) }
    }

    package mutating func set<Subject>(_ key: ExactString, _ identity: Identity<Subject>?) {
        if let identity { object[key] = .string(ExactString(identity.description)) }
    }

    package mutating func set<Subject>(_ key: ExactString, _ identities: [Identity<Subject>]) {
        set(key, texts: identities.map { ExactString($0.description) })
    }

    package mutating func set(_ key: ExactString, texts: [ExactString]) {
        if !texts.isEmpty { object[key] = .array(texts.map(JSON.string)) }
    }

    package mutating func set<Item: Storable>(_ key: ExactString, _ items: [Item]) {
        if !items.isEmpty { object[key] = .array(items.map(\.json)) }
    }

    package func finish(_ extras: JSONObject) -> JSON {
        var result = object
        result.append(extras)
        return .object(result)
    }
}
