import Foundation
import ProjectModel

/// Something the app keeps in a small file of its own, read by older and newer versions of the app alike.
protocol Remembered: Codable {
    /// What each part is when the file does not mention it.
    static var usual: Self { get }
    /// The same for the fields inside parts that can be absent, by the path to that part.
    static var usualParts: [String: any Encodable] { get }
}

/// Reads and writes such files. A field the file lacks gets its usual value, one it cannot use is passed over,
/// and one this version does not know is kept.
enum RememberedFile {
    static func read<Value: Remembered>(_ type: Value.Type = Value.self, from url: URL) -> Value? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? decode(object(data))
    }

    static func write<Value: Remembered>(_ value: Value, to url: URL) throws {
        var fields = try object(JSONEncoder().encode(value))
        if let data = try? Data(contentsOf: url), let earlier = try? object(data),
           let known = try? object(JSONEncoder().encode(decode(earlier) as Value)) {
            fields = keep(earlier, notIn: known, with: fields)
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSON.object(fields).data.write(to: url, options: .atomic)
    }

    private static func object(_ data: Data) throws -> JSONObject {
        guard case .object(let object) = try JSON(data: data) else { throw CocoaError(.fileReadCorruptFile) }
        return object
    }

    private static func decode<Value: Remembered>(_ file: JSONObject) throws -> Value {
        let usual = try object(JSONEncoder().encode(Value.usual))
        let parts = try Value.usualParts.mapValues { try object(JSONEncoder().encode($0)) }
        func value(_ fields: JSONObject) throws -> Value {
            let whole = fill(fields, usual: usual, parts: parts, path: "")
            return try JSONDecoder().decode(Value.self, from: JSON.object(whole).data)
        }
        if let value = try? value(file) { return value }
        // One field that makes no sense must not cost the others.
        var usable = JSONObject()
        for member in file.members {
            var next = usable
            next[member.key] = member.value
            if (try? value(next)) != nil { usable = next }
        }
        return try value(usable)
    }

    private static func fill(_ file: JSONObject, usual: JSONObject, parts: [String: JSONObject], path: String) -> JSONObject {
        var result = usual
        for member in file.members {
            let place = path.isEmpty ? member.key.string : "\(path).\(member.key.string)"
            guard case .object(let fields) = member.value else {
                result[member.key] = member.value
                continue
            }
            var inside = parts[place] ?? JSONObject()
            if case .object(let usual)? = usual[member.key] { inside = usual }
            result[member.key] = .object(fill(fields, usual: inside, parts: parts, path: place))
        }
        return result
    }

    /// Adds what only the earlier file had and this version did not recognise.
    private static func keep(_ earlier: JSONObject, notIn known: JSONObject, with new: JSONObject) -> JSONObject {
        var result = new
        for member in earlier.members {
            if let recognised = known[member.key] {
                if case .object(let old) = member.value, case .object(let part) = recognised, case .object(let now)? = new[member.key] {
                    result[member.key] = .object(keep(old, notIn: part, with: now))
                }
            } else if result[member.key] == nil {
                result[member.key] = member.value
            }
        }
        return result
    }
}
