import Foundation
import ProjectFile
import ProjectModel

/// Stands in for a program that knows only format 1.0. Everything 1.1 added is given a name this code does not
/// know either, so it goes through the same handling of unknown data that 1.0 had.
enum OlderProgram {
    private static let added: [String: [ExactString]] = [
        PartPath.project: ["labels", "wordTarget", "dayTarget"],
        PartPath.decisions: ["names", "world"],
        PartPath.sections: ["labels", "wordTarget"],
    ]

    static func hide(_ parts: [String: JSON]) -> [String: JSON] {
        rename(parts) { name, hidden, object in
            object[hidden] = object[name]
            object[name] = nil
        }
    }

    static func reveal(_ parts: [String: JSON]) -> [String: JSON] {
        rename(parts) { name, hidden, object in
            guard let value = object[hidden] else { return }
            object[name] = value
            object[hidden] = nil
        }
    }

    private static func rename(
        _ parts: [String: JSON], _ body: @escaping (ExactString, ExactString, inout JSONObject) -> Void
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
            result[path] = change(json, added[path.hasPrefix(PartPath.sections) ? PartPath.sections : path] ?? [])
        }
        return result
    }
}
