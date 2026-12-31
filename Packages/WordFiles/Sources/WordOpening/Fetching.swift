import Foundation

/// Copies the author's document to a place of our own, so that nothing ever works on the original.
struct Fetching: Sendable {
    /// Whether all of a file is on this Mac, and how to have it brought here. Tests have a cloud of their own.
    struct Cloud: Sendable {
        enum State { case here, elsewhere, stuck }
        var state: @Sendable (URL) throws -> State
        var bring: @Sendable (URL) throws -> Void

        static let iCloud = Cloud(
            state: { file in
                // The address remembers what it was asked before.
                var file = file
                file.removeAllCachedResourceValues()
                let facts = try file.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey, .ubiquitousItemDownloadingErrorKey])
                guard facts.isUbiquitousItem == true, facts.ubiquitousItemDownloadingStatus == .notDownloaded else { return .here }
                return facts.ubiquitousItemDownloadingError == nil ? .elsewhere : .stuck
            },
            bring: { try FileManager.default.startDownloadingUbiquitousItem(at: $0) }
        )
    }

    var cloud = Cloud.iCloud
    /// How long another app may take to save what it has not saved yet.
    var patience: TimeInterval = 10
    /// Between two looks at a download.
    var pause = Duration.milliseconds(300)

    func copy(_ file: URL, to target: URL, whileWaiting: @Sendable () -> Void) async throws {
        // It can't be read at all, for example because it was thrown away.
        guard (try? file.checkResourceIsReachable()) == true else { throw PagesFailure.unreadable }
        if try cloud.state(file) != .here {
            whileWaiting()
            do { try cloud.bring(file) } catch { throw PagesFailure.inCloud }
            // What went wrong the last time is still written there for a moment.
            var stuck = 0
            while stuck < 10 {
                let state = try cloud.state(file)
                if state == .here { break }
                stuck = state == .stuck ? stuck + 1 : 0
                try await Task.sleep(for: pause)
            }
            if stuck == 10 { throw PagesFailure.inCloud }
        }
        let patience = patience
        try await Blocking.run {
            // Pages may have the document open, with words in it that are not in the file yet. Asked like this, it saves them
            // first, as it would a moment later anyway. If it doesn't, the file as it is has to do.
            do { try Self.copy(file, to: target, patience: patience, options: []) } catch CocoaError.userCancelled {
                try Self.copy(file, to: target, patience: nil, options: .withoutChanges)
            }
            Self.unlock(target)
        }
    }

    private static func copy(_ file: URL, to target: URL, patience: TimeInterval?, options: NSFileCoordinator.ReadingOptions) throws {
        let coordinator = NSFileCoordinator()
        nonisolated(unsafe) let asked = coordinator
        let tooLong = DispatchWorkItem { asked.cancel() }
        if let patience { DispatchQueue.global().asyncAfter(deadline: .now() + patience, execute: tooLong) }
        var problem: NSError?, result: Result<Void, any Error> = .failure(PagesFailure.unreadable)
        coordinator.coordinate(readingItemAt: file, options: options, error: &problem) { url in
            // From here on it is only a matter of size.
            tooLong.cancel()
            result = Result { try FileManager.default.copyItem(at: url, to: target) }
        }
        tooLong.cancel()
        if let problem { throw problem }
        try result.get()
    }

    /// A document that is locked in the Finder has a locked copy, and that could never be deleted again.
    private static func unlock(_ copy: URL) {
        let files = FileManager.default
        func free(_ url: URL) {
            try? files.setAttributes([.immutable: false], ofItemAtPath: url.path)
            var isFolder: ObjCBool = false
            guard files.fileExists(atPath: url.path, isDirectory: &isFolder) else { return }
            try? files.setAttributes([.posixPermissions: isFolder.boolValue ? 0o700 : 0o600], ofItemAtPath: url.path)
            guard isFolder.boolValue else { return }
            for name in (try? files.contentsOfDirectory(atPath: url.path)) ?? [] { free(url.appending(path: name)) }
        }
        free(copy)
    }
}

/// Work that holds up its thread, on one that nobody else waits for.
public enum Blocking {
    public static func run<Result: Sendable>(_ work: @escaping @Sendable () throws -> Result) async throws -> Result {
        try await withCheckedThrowingContinuation { done in
            let thread = Thread { done.resume(with: Swift.Result { try work() }) }
            thread.qualityOfService = .userInitiated
            thread.start()
        }
    }
}
