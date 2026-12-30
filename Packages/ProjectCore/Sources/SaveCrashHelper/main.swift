// Saves a project and dies on purpose, so the tests can look at what a real crash leaves behind.
//
//   SaveCrashHelper at <step> <swap|move> <target> <new>
//       Replaces the project in <target> with the one in <new>, and is killed at the given step.
//       Exits normally if the save has fewer steps than that.
//   SaveCrashHelper loop <swap|move> <target> <first> <second>
//       Saves the two in turn until someone kills it.
//
// A path can also be given as "bookmark:" and a bookmark in Base64. When this runs in a sandbox, resolving
// the bookmark grants the same access to that one file as choosing it in an Open panel.

import Darwin
import Foundation
import ProjectFile
import ProjectModel

func path(_ argument: String) throws -> String {
    let mark = "bookmark:"
    guard argument.hasPrefix(mark) else { return argument }
    guard let data = Data(base64Encoded: String(argument.dropFirst(mark.count))) else { throw CocoaError(.fileReadCorruptFile) }
    var isStale = false
    return try URL(resolvingBookmarkData: data, bookmarkDataIsStale: &isStale).path
}

/// The app's own folder. In a sandbox this is inside the container. Each test uses another one.
let safeFolder = URL.applicationSupportDirectory.appending(
    path: ProcessInfo.processInfo.environment["SAFE_FOLDER_NAME"] ?? "save-crash-helper", directoryHint: .isDirectory
)

func run(_ given: [String]) throws {
    if given == ["safe-folder"] {
        FileHandle.standardOutput.write(Data(safeFolder.path.utf8))
        return
    }
    guard given.count == 5 else { throw CocoaError(.featureUnsupported) }
    let arguments = try given.map(path)
    let stepNumber = Int(arguments[1])
    var options = SaveOptions(safeFolder: safeFolder)
    if arguments[0] == "at", let stepNumber {
        options.usesSwap = arguments[2] == "swap"
        var package = try ProjectPackage.open(URL(filePath: arguments[3], directoryHint: .isDirectory))
        package.project = try ProjectPackage.open(URL(filePath: arguments[4], directoryHint: .isDirectory)).project
        var passed = 0
        try package.save(options: options) { _ in
            if passed == stepNumber {
                // The same as a crash or a forced quit: nothing gets to clean up.
                kill(getpid(), SIGKILL)
                while true { pause() }
            }
            passed += 1
        }
    } else if arguments[0] == "loop" {
        options.usesSwap = arguments[1] == "swap"
        var package = try ProjectPackage.open(URL(filePath: arguments[2], directoryHint: .isDirectory))
        let projects = try arguments[3...].map {
            try ProjectPackage.open(URL(filePath: $0, directoryHint: .isDirectory)).project
        }
        FileHandle.standardOutput.write(Data("ready\n".utf8))
        while true {
            for project in projects {
                package.project = project
                try package.save(options: options)
            }
        }
    } else {
        throw CocoaError(.featureUnsupported)
    }
}

do {
    try run(Array(CommandLine.arguments.dropFirst()))
} catch {
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(2)
}
