import Foundation
import ProjectModel

/// Lists every file a save wrote, with its size and fingerprint. It is written last, so a package
/// with a manifest that matches is a package that was finished.
package struct Manifest {
    package struct Entry: Hashable, Sendable {
        package var bytes: Int
        package var fingerprint: String
    }

    package var format: FormatVersion
    package var project: ProjectID
    package var files: [String: Entry]
    package var extras = JSONObject()

    package init(format: FormatVersion, project: ProjectID, files: [String: Entry], extras: JSONObject) {
        self.format = format
        self.project = project
        self.files = files
        self.extras = extras
    }

    package init(json: JSON) throws {
        var fields = try FieldReader(json, place: "manifest")
        guard let formatJSON = fields.value("format") else {
            throw FormatError(place: "manifest.format", reason: "is missing")
        }
        var formatFields = try FieldReader(formatJSON, place: "manifest.format")
        guard let major = try formatFields.integer("major"), let minor = try formatFields.integer("minor"),
              major > 0, minor >= 0
        else { throw FormatError(place: "manifest.format", reason: "is not a version") }
        format = FormatVersion(major: major, minor: minor)
        project = try fields.requiredIdentity("project")
        files = [:]
        for (index, json) in try fields.values("files").enumerated() {
            var entry = try FieldReader(json, place: "manifest.files[\(index)]")
            let path = try entry.requiredText("path").string
            files[path] = Entry(
                bytes: try entry.integer("bytes") ?? 0,
                fingerprint: try entry.requiredText("sha256").string
            )
        }
        extras = fields.rest
    }

    package var json: JSON {
        var fields = FieldWriter()
        var version = FieldWriter()
        version.set("major", .integer(format.major))
        version.set("minor", .integer(format.minor))
        fields.set("format", version.finish(JSONObject()))
        fields.set("project", project)
        fields.set("files", .array(files.keys.sorted().map { path in
            let entry = files[path] ?? Entry(bytes: 0, fingerprint: "")
            var fields = FieldWriter()
            fields.set("path", .string(ExactString(path)))
            fields.set("bytes", .integer(entry.bytes))
            fields.set("sha256", .string(ExactString(entry.fingerprint)))
            return fields.finish(JSONObject())
        }))
        return fields.finish(extras)
    }
}
