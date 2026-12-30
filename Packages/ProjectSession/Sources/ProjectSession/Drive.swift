import Foundation

/// Work that may wait for a slow drive. It has threads of its own, so a drive that hangs never holds up the rest of
/// the app, least of all the main thread.
enum Background {
    private static let queue = DispatchQueue(label: "files", qos: .userInitiated, attributes: .concurrent)

    static func run<Value: Sendable>(_ body: @escaping @Sendable () -> Value) async -> Value {
        await withCheckedContinuation { done in queue.async { done.resume(returning: body()) } }
    }
}

/// Which drive a file is on, and what went wrong with it.
enum Drive {
    /// The drive's own address, or "/" for the Mac's. macOS puts every other drive in one folder.
    static func root(of path: String) -> String {
        let parts = path.split(separator: "/", maxSplits: 2)
        return parts.count > 1 && parts[0] == "Volumes" ? "/Volumes/\(parts[1])" : "/"
    }

    static func isAway(_ url: URL) -> Bool {
        let root = root(of: url.path)
        let mounted = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil) ?? []
        return root != "/" && !mounted.contains { $0.path == root }
    }

    static func isFull(_ error: any Error) -> Bool {
        has(error, [ENOSPC, EDQUOT], [.fileWriteOutOfSpace])
    }

    static func isRefused(_ error: any Error) -> Bool {
        has(error, [EPERM, EACCES, EROFS], [.fileReadNoPermission, .fileWriteNoPermission, .fileWriteVolumeReadOnly])
    }

    private static func has(_ error: any Error, _ posix: [Int32], _ cocoa: [CocoaError.Code]) -> Bool {
        var next: NSError? = error as NSError
        while let error = next {
            if error.domain == NSPOSIXErrorDomain, posix.contains(Int32(error.code)) { return true }
            if error.domain == NSCocoaErrorDomain, cocoa.contains(where: { $0.rawValue == error.code }) { return true }
            next = error.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return false
    }
}
