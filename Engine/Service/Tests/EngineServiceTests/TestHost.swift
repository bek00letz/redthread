import Foundation
import Testing

/// The app built by assemble.sh, run as a separate process.
enum TestHost {
    struct Failure: Error, CustomStringConvertible {
        var description: String
    }

    static let app = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: ".build/TestHost.app")

    /// The service bundle whose identifier ends in `name`.
    static func service(_ name: String) throws -> URL {
        let services = try FileManager.default.contentsOfDirectory(
            at: app.appending(path: "Contents/XPCServices"), includingPropertiesForKeys: nil)
        return try #require(services.first { $0.lastPathComponent.hasSuffix(".\(name).xpc") })
    }

    static func run<Report: Decodable>(_ arguments: String...) throws -> Report {
        let result = try launch(app.appending(path: "Contents/MacOS/EngineTestHost"), arguments)
        // Status 0 means the host itself is still standing at the end.
        guard result.status == 0 else {
            throw Failure(description: "The host ended with \(result.status). \(result.errors)")
        }
        return try JSONDecoder().decode(Report.self, from: result.output)
    }

    static func launch(_ tool: URL, _ arguments: [String]) throws -> (status: Int32, output: Data, errors: String) {
        let process = Process()
        let output = Pipe()
        let errors = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try Data().write(to: errors)
        defer { try? FileManager.default.removeItem(at: errors) }
        process.executableURL = tool
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = try FileHandle(forWritingTo: errors)
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, data, (try? String(contentsOf: errors, encoding: .utf8)) ?? "")
    }
}

/// Adds lines to the report the workflow shows, when there is one.
func record(_ lines: [String]) {
    let text = lines.joined(separator: "\n") + "\n\n"
    print(text)
    guard let path = ProcessInfo.processInfo.environment["ENGINE_REPORT"] else { return }
    let existing = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
    try? (existing + text).write(toFile: path, atomically: true, encoding: .utf8)
}
