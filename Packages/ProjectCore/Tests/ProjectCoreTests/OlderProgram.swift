import Foundation
import ProjectFile
import ProjectModel

/// Stands in for a program that knows only an older minor version. Everything added since is given a name this code does
/// not know either, so it goes through the same handling of unknown data that the older one had.
enum OlderProgram {
    /// What each minor version added.
    private static let added: [Int: [String: [ExactString]]] = [
        1: [
            PartPath.project: ["labels", "wordTarget", "dayTarget"],
            PartPath.decisions: ["names", "world"],
            PartPath.sections: ["labels", "wordTarget"],
        ],
        2: [PartPath.decisions: ["comesBack", "real"]],
        // `conclusions` came to 1.2 later, without a number of its own. To know 2 here is to know 1.2 as it was before.
        3: [PartPath.decisions: ["conclusions"], PartPath.project: ["pages"]],
    ]

    /// Files that came later. The older program carries them along beside the project.
    private static let files = [3: PartPath.board]

    static func unknownFiles(in parts: [String: JSON]) -> [String: JSON] { parts.filter { $0.key.hasPrefix("hidden-") } }

    /// - Parameter minor: the newest version the older program knows.
    static func hide(_ parts: [String: JSON], after minor: Int) -> [String: JSON] {
        var parts = rename(parts, after: minor) { name, hidden, object in
            object[hidden] = object[name]
            object[name] = nil
        }
        for (_, path) in files.filter({ $0.key > minor }) { parts["hidden-\(path)"] = parts.removeValue(forKey: path) }
        return parts
    }

    static func reveal(_ parts: [String: JSON]) -> [String: JSON] {
        let parts = Dictionary(uniqueKeysWithValues: parts.map { ($0.key.hasPrefix("hidden-") ? String($0.key.dropFirst(7)) : $0.key, $0.value) })
        return rename(parts, after: 0) { name, hidden, object in
            guard let value = object[hidden] else { return }
            object[name] = value
            object[hidden] = nil
        }
    }

    private static func rename(
        _ parts: [String: JSON], after minor: Int, _ body: @escaping (ExactString, ExactString, inout JSONObject) -> Void
    ) -> [String: JSON] {
        func change(_ json: JSON, _ names: [ExactString]) -> JSON {
            switch json {
            case .array(let values): return .array(values.map { change($0, names) })
            case .object(var object):
                for member in object.members { object[member.key] = change(member.value, names) }
                for name in names { body(name, ExactString("hidden-\(name)"), &object) }
                return .object(object)
            default: return json
            }
        }
        var result: [String: JSON] = [:]
        for (path, json) in parts {
            let part = path.hasPrefix(PartPath.sections) ? PartPath.sections : path
            result[path] = change(json, added.filter { $0.key > minor }.flatMap { $0.value[part] ?? [] })
        }
        return result
    }
}
