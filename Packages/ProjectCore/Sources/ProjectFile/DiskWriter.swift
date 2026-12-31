import Darwin
import Foundation

/// The few file operations that saving depends on, each doing exactly one thing and reporting failure.
enum Disk {
    static func failure(_ url: URL) -> CocoaError {
        let code = errno
        return CocoaError(.fileWriteUnknown, userInfo: [
            NSFilePathErrorKey: url.path,
            NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(code)),
        ])
    }

    /// Writes a new file and waits for it to reach the disk. `halfway` runs with half the bytes written.
    static func write(_ data: Data, to url: URL, halfway: () throws -> Void = {}) throws {
        let file = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o644)
        guard file >= 0 else { throw failure(url) }
        defer { close(file) }
        let middle = data.count / 2
        try write(data.prefix(middle), to: file, url)
        try halfway()
        try write(data.dropFirst(middle), to: file, url)
        guard fsync(file) == 0 else { throw failure(url) }
    }

    static func write(_ data: Data, to file: Int32, _ url: URL) throws {
        try data.withUnsafeBytes { buffer in
            var offset = 0
            while offset < buffer.count {
                let written = Darwin.write(file, buffer.baseAddress! + offset, buffer.count - offset)
                if written < 0 {
                    if errno == EINTR { continue }
                    throw failure(url)
                }
                offset += written
            }
        }
    }

    /// Makes sure a folder's own list of names has reached the disk. With `completely`, also empties the
    /// drive's own cache, so everything written before is safe from a power cut.
    static func flush(_ url: URL, completely: Bool = false) throws {
        let file = open(url.path, O_RDONLY | O_CLOEXEC)
        guard file >= 0 else { throw failure(url) }
        defer { close(file) }
        if completely, fcntl(file, F_FULLFSYNC) == 0 { return }
        // Some network and external volumes cannot do the stronger one.
        guard fsync(file) == 0 || errno == EINVAL || errno == ENOTSUP else { throw failure(url) }
    }

    /// Makes sure something that was just moved to a new name stays there after a power cut.
    ///
    /// The name is kept by the folder around it. A sandboxed app may use the project the author chose, but not
    /// open that folder. Flushing the project itself then has the same effect: it empties the drive's cache,
    /// and with it every change of name made before.
    static func settle(_ url: URL) throws {
        do {
            try flush(url.deletingLastPathComponent(), completely: true)
        } catch let error as CocoaError where error.isRefusal {
            try flush(url, completely: true)
        }
    }

    /// Exchanges two folders in one step that cannot be interrupted halfway.
    /// Returns false where the volume cannot do that.
    static func swap(_ first: URL, _ second: URL) throws -> Bool {
        if renamex_np(first.path, second.path, UInt32(RENAME_SWAP)) == 0 { return true }
        if errno == ENOTSUP || errno == EINVAL { return false }
        throw failure(second)
    }

    static func move(_ source: URL, to target: URL) throws {
        guard rename(source.path, target.path) == 0 else { throw failure(target) }
    }

    /// Finder tags and the like belong to the author's file, not to one save of it.
    static func copyAttributes(from source: URL, to target: URL) {
        _ = copyfile(source.path, target.path, nil, copyfile_flags_t(COPYFILE_XATTR | COPYFILE_ACL))
    }

    /// Marks a folder as in use until the handle is closed, or the app is gone. Nil if it is in use already, or can't be.
    static func lock(_ folder: URL) -> Int32? {
        let handle = open(folder.path, O_RDONLY | O_CLOEXEC | O_DIRECTORY)
        guard handle >= 0 else { return nil }
        if flock(handle, LOCK_EX | LOCK_NB) == 0 { return handle }
        close(handle)
        return nil
    }

    static func isLocked(_ folder: URL) -> Bool {
        let handle = open(folder.path, O_RDONLY | O_CLOEXEC | O_DIRECTORY)
        guard handle >= 0 else { return false }
        defer { close(handle) }
        return flock(handle, LOCK_EX | LOCK_NB) != 0 && errno == EWOULDBLOCK
    }
}

/// Writes one small file so that it is there whole or not at all, and still there after a crash.
public enum SafeFile {
    public static func write(_ data: Data, to url: URL) throws {
        let folder = url.deletingLastPathComponent(), new = folder.appending(path: "new \(UUID().uuidString)")
        do {
            try Disk.write(data, to: new)
            try Disk.move(new, to: url)
        } catch {
            try? FileManager.default.removeItem(at: new)
            throw error
        }
        try Disk.flush(folder)
    }
}

extension CocoaError {
    /// The system does not allow this process to do that, as opposed to it having failed.
    var isRefusal: Bool {
        guard let cause = userInfo[NSUnderlyingErrorKey] as? NSError, cause.domain == NSPOSIXErrorDomain else { return false }
        return cause.code == Int(EPERM) || cause.code == Int(EACCES)
    }
}
