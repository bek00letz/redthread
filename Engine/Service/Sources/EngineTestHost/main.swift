import Foundation

// A stand-in for the app: a sandboxed bundle with the engine service inside,
// and no window. It runs one scenario and prints a report.

let arguments = Array(CommandLine.arguments.dropFirst())
let output = JSONEncoder()
output.outputFormatting = [.prettyPrinted, .sortedKeys]

do {
    let report = try await Scenarios.run(arguments)
    FileHandle.standardOutput.write(try output.encode(report))
} catch {
    FileHandle.standardError.write(Data("The scenario failed: \(error)\n".utf8))
    exit(EXIT_FAILURE)
}
