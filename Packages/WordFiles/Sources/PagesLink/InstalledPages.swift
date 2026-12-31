import AppKit
import Synchronization
import WordFiles
import WordOpening

/// The Pages on this Mac. It is started out of sight and asked with Apple events, for which the author gives macOS their
/// permission once.
///
/// App.entitlements names the same identifiers. The sandbox lets nothing else be asked.
public final class InstalledPages: PagesApp {
    /// There are two, and both can be on one Mac: the one from 2026 on, and the one before.
    public static let identifiers = ["com.apple.Pages", "com.apple.iWork.Pages"]

    private struct Running { var identifier: String, process: pid_t }
    private let running = Mutex<Running?>(nil)

    public init() {}

    public func find() async -> URL? {
        Self.identifiers.compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
            .max { Self.version($0).compare(Self.version($1), options: .numeric) == .orderedAscending }
    }

    private static func version(_ app: URL) -> String {
        Bundle(url: app)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    @MainActor
    public func show() {
        guard let application else {
            // It is gone by now, so this is a start like any other.
            Task { if let app = await find() { _ = try? await NSWorkspace.shared.openApplication(at: app, configuration: .init()) } }
            return
        }
        application.unhide()
        NSApp.yieldActivation(to: application)
        application.activate(from: .current)
    }

    // MARK: Starting and quitting

    public func start(_ app: URL) async throws -> Bool {
        guard let identifier = Bundle(url: app)?.bundleIdentifier else { throw PagesFailure.notInstalled }
        if let there = NSRunningApplication.runningApplications(withBundleIdentifier: identifier).first(where: { !$0.isTerminated }) {
            running.withLock { $0 = Running(identifier: identifier, process: there.processIdentifier) }
            return false
        }
        let how = NSWorkspace.OpenConfiguration()
        how.activates = false
        how.hides = true
        how.addsToRecentItems = false
        how.promptsUserIfNeeded = false
        // What "launch" means in AppleScript: start, and don't begin with a panel for choosing a document.
        how.appleEvent = NSAppleEventDescriptor(
            eventClass: code("ascr"), eventID: code("noop"), targetDescriptor: nil,
            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID)
        )
        do {
            let started = try await NSWorkspace.shared.openApplication(at: app, configuration: how)
            running.withLock { $0 = Running(identifier: identifier, process: started.processIdentifier) }
        } catch { throw PagesFailure.notStarted }
        return true
    }

    private var application: NSRunningApplication? {
        running.withLock { $0?.process }.flatMap(NSRunningApplication.init(processIdentifier:)).flatMap { $0.isTerminated ? nil : $0 }
    }

    private func waitUntilReady() async throws {
        for _ in 0..<300 {
            guard let application else { throw PagesFailure.closed }
            if application.isFinishedLaunching { return }
            try await Task.sleep(for: .milliseconds(200))
        }
        throw PagesFailure.noAnswer
    }

    public func quitIfUnused() async {
        try? await waitUntilReady()
        guard let application, !application.isActive else { return }
        do {
            guard try await ask(.names).texts.isEmpty else { return }
            _ = try await ask(.quit)
        } catch PagesFailure.notAllowed {
            // Then nothing was opened in it either. This is what the Dock does.
            application.terminate()
        } catch { return }
        // Until it is really gone, it would still be found as running.
        for _ in 0..<50 where !application.isTerminated { try? await Task.sleep(for: .milliseconds(100)) }
    }

    // MARK: Asking

    public func needsPermission() async throws -> Bool {
        try await waitUntilReady()
        switch Int(try await permission(asking: false)) {
        case Int(noErr): return false
        case Int(errAEEventWouldRequireUserConsent): return true
        case let number: throw Self.failure(number) ?? .noAnswer
        }
    }

    public func askPermission() async throws {
        // This waits for the author, however long they take.
        let answer = Int(try await permission(asking: true))
        if answer != Int(noErr) { throw Self.failure(answer) ?? .noAnswer }
    }

    private func permission(asking: Bool) async throws -> OSStatus {
        guard let identifier = running.withLock({ $0?.identifier }) else { throw PagesFailure.closed }
        return try await Blocking.run {
            let app = NSAppleEventDescriptor(bundleIdentifier: identifier)
            guard let address = app.aeDesc else { return OSStatus(procNotFound) }
            return AEDeterminePermissionToAutomateTarget(address, code("****"), code("****"), asking)
        }
    }

    public func open(_ file: URL) async throws {
        do {
            _ = try await ask(.open(file))
            guard try await document(file) != nil else { throw PagesFailure.notOpened }
        } catch Trouble.refused { throw PagesFailure.notOpened }
    }

    /// The name Pages gives to one of our copies. If Pages says where it is, it has to be in the very place of that copy, so a
    /// document of the author's can never be meant.
    private func document(_ file: URL) async throws -> String? {
        let full = file.lastPathComponent, short = file.deletingPathExtension().lastPathComponent
        for name in try await ask(.names).texts where name == full || name == short {
            // One from a very old version may count as new, without a place.
            if let place = try? await ask(.place(name)).place, !Self.isSame(place, file) { continue }
            return name
        }
        return nil
    }

    /// The folder of a copy has a name of its own, and the way to it can be written in more than one way.
    static func isSame(_ one: URL, _ other: URL) -> Bool { one.pathComponents.suffix(2) == other.pathComponents.suffix(2) }

    public func words(of file: URL) async -> OriginalWords {
        guard let name = try? await document(file) else { return OriginalWords() }
        // What Pages doesn't answer is not worth failing for. Only the comparison is poorer then.
        var words = OriginalWords(text: try? await ask(.text(name)).texts.first)
        for box in Question.Box.allCases { words.boxes += (try? await ask(.boxes(name, box)).texts) ?? [] }
        for media in Question.Media.allCases { words.moviesAndSounds += (try? await ask(.count(name, media)).number) ?? 0 }
        return words
    }

    public func export(_ file: URL, to target: URL) async throws {
        do {
            guard let name = try await document(file) else { throw PagesFailure.closed }
            _ = try await ask(.export(name, target))
        } catch Trouble.refused { throw PagesFailure.notExported }
    }

    public func close(_ file: URL) async {
        guard let name = try? await document(file) else { return }
        _ = try? await ask(.close(name))
    }

    /// Pages answered that it can't.
    private enum Trouble: Error { case refused(Int) }

    /// An answer, with only what is of use from it.
    private struct Answer: Sendable {
        var texts: [String] = []
        var place: URL?
        var number = 0
    }

    private func ask(_ question: Question) async throws -> Answer {
        guard let identifier = running.withLock({ $0?.identifier }) else { throw PagesFailure.closed }
        return try await Blocking.run {
            let event = question.event(to: NSAppleEventDescriptor(bundleIdentifier: identifier)), reply: NSAppleEventDescriptor
            do {
                // Nobody would see a question that Pages asks out of sight.
                reply = try event.sendEvent(options: [.waitForReply, .neverInteract], timeout: question.patience)
            } catch {
                throw Self.failure((error as NSError).code) ?? Trouble.refused((error as NSError).code)
            }
            if let number = reply.paramDescriptor(forKeyword: code("errn"))?.int32Value, number != 0 {
                throw Self.failure(Int(number)) ?? Trouble.refused(Int(number))
            }
            let result = reply.paramDescriptor(forKeyword: code("----"))
            return Answer(texts: result?.texts ?? [], place: result?.fileURLValue, number: Int(result?.int32Value ?? 0))
        }
    }

    /// Nil if Pages was there and said no to this one thing.
    static func failure(_ number: Int) -> PagesFailure? {
        switch number {
        case Int(errAEEventNotPermitted), Int(errAEEventWouldRequireUserConsent), Int(errAEPrivilegeError): .notAllowed
        case Int(errAETimeout): .noAnswer
        case Int(procNotFound), Int(connectionInvalid), Int(noOutstandingHLE): .closed
        default: nil
        }
    }
}
