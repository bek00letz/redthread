@_spi(Testing) import EngineClient
import Foundation
import HostReports
import Synchronization

enum Scenarios {
    enum Problem: Error {
        case unknownScenario
        case missingService(String)
        case missingText(String)
        case succeededUnexpectedly
        /// The work was done before anybody stopped it, which says nothing about stopping.
        case doneTooSoon
        case didNotRecover
    }

    static func run(_ arguments: [String]) async throws -> any Encodable & Sendable {
        switch arguments.first {
        case "info": return try await info()
        case "analyze": return try await analyze()
        case "crash": return try await crash(rounds: 3)
        case "hang": return try await hang()
        case "cancel": return try await cancel()
        case "reach" where arguments.count == 4:
            return try await reach(address: arguments[1], host: arguments[2], file: arguments[3])
        default: throw Problem.unknownScenario
        }
    }

    // MARK: Scenarios

    private static func info() async throws -> InfoReport {
        let client = try connect()
        let info = try await client.info()
        var answer = "answered"
        do {
            let _: Ignored = try await client.perform("fault.hang", payload: Ignored(), limit: .seconds(5))
        } catch EngineError.refused(let code) {
            answer = code
        }
        return InfoReport(
            engineRevision: info.engineRevision, operations: info.operations,
            processID: try await client.status().processID, faultAnswer: answer)
    }

    private static func analyze() async throws -> AnalysisReport {
        let client = try connect()
        var novel = try text("pride-and-prejudice", project: "novel")
        var runs = [try await measured("Novel, first time", novel, client)]
        novel.revision += 1
        runs.append(try await measured("Novel again, unchanged", novel, client))
        let middle = novel.sections.count / 2
        novel.sections[middle].blocks[1].text += " Nobody had expected it."
        novel.revision += 1
        runs.append(try await measured("Novel again, one paragraph changed", novel, client))
        runs.append(try await measured("Two alphabets", try text("two-alphabets", project: "short"), client))
        return AnalysisReport(runs: runs)
    }

    private static func crash(rounds: Int) async throws -> RecoveryReport {
        let client = try connect(key: "FaultServiceName")
        var report = RecoveryReport(hostProcessID: getpid(), rounds: [])
        for _ in 0..<rounds {
            let round = try await recovery(client) {
                let _: Ignored = try await client.perform(
                    "fault.panicInWorker", payload: AnalyzePayload(snapshot: sample(revision: 1)), limit: .seconds(60))
            }
            report.rounds.append(round)
        }
        return report
    }

    private static func hang() async throws -> RecoveryReport {
        let client = try connect(key: "FaultServiceName")
        let before = try await client.status().processID
        var round = try await recovery(client) {
            let _: Ignored = try await client.perform("fault.hang", payload: Ignored(), limit: .seconds(1))
        }
        // The service serves others while one request hangs, then ends itself.
        let deadline = ContinuousClock.now + .seconds(60)
        while round.processIDAfter == before {
            guard ContinuousClock.now < deadline else { throw Problem.didNotRecover }
            try await Task.sleep(for: .milliseconds(250))
            round.processIDAfter = (try? await client.status().processID) ?? before
        }
        return RecoveryReport(hostProcessID: getpid(), rounds: [round])
    }

    private static func cancel() async throws -> RecoveryReport {
        let client = try connect()
        let novel = try text("pride-and-prejudice", project: "novel")
        var report = RecoveryReport(hostProcessID: getpid(), rounds: [])
        // A shared Mac isn't always as fast as it was when it was measured. Work that is done before it is stopped is tried
        // again and stopped earlier. Work that goes on after it was stopped is a failure, as before.
        func stop(after planned: Duration) async throws {
            var delay = planned
            for _ in 0..<10 {
                var isTooSoon = false
                let round = try await recovery(client) {
                    let isDone = Mutex(false)
                    let task = Task {
                        defer { isDone.withLock { $0 = true } }
                        return try await client.analyze(novel)
                    }
                    try await Task.sleep(for: delay)
                    isTooSoon = isDone.withLock { $0 }
                    task.cancel()
                    _ = try await task.value
                    if isTooSoon { throw Problem.doneTooSoon }
                }
                guard isTooSoon else { return report.rounds.append(round) }
                delay = delay * 0.7
            }
            throw Problem.doneTooSoon
        }
        // While the engine parses, which it does first.
        try await stop(after: .seconds(1))
        // A full run leaves the parsing remembered, so later runs go straight
        // to the steps after it, which the engine cannot leave halfway. Their
        // length depends on the machine, so it is measured, not assumed.
        _ = try await client.analyze(novel)
        let whole = try await ContinuousClock().measure { _ = try await client.analyze(novel) }
        for part in [0.2, 0.4, 0.6, 0.8] {
            try await stop(after: whole * part)
        }
        return report
    }

    private static func reach(address: String, host: String, file: String) async throws -> ReachReport {
        struct Payload: Encodable, Sendable {
            var address: String
            var host: String
            var file: String
        }
        struct Answer: Decodable, Sendable {
            var attempts: [ReachReport.Attempt]
        }
        let payload = Payload(address: address, host: host, file: file)
        let sandboxed: Answer = try await connect(key: "FaultServiceName")
            .perform("fault.reach", payload: payload, limit: .seconds(60))
        let unconfined: Answer = try await connect(key: "UnconfinedServiceName")
            .perform("fault.reach", payload: payload, limit: .seconds(60))
        return ReachReport(sandboxed: sandboxed.attempts, unconfined: unconfined.attempts)
    }

    // MARK: Parts

    private struct Ignored: Codable, Sendable {}

    private struct AnalyzePayload: Encodable, Sendable {
        var snapshot: Snapshot
        var decisions = Decisions()
    }

    private static func connect(key: String = XPCEngineConnection.serviceNameKey) throws -> EngineClient {
        guard let connection = XPCEngineConnection(key: key) else { throw Problem.missingService(key) }
        return EngineClient(connection: connection)
    }

    /// Runs something that must fail, then an ordinary analysis on the same client.
    private static func recovery(
        _ client: EngineClient, after fail: () async throws -> Void
    ) async throws -> RecoveryReport.Round {
        let clock = ContinuousClock()
        let before = try await client.status().processID
        let started = clock.now
        var failure: String?
        do {
            try await fail()
        } catch {
            failure = error is CancellationError ? "cancelled" : "\(error)"
        }
        guard let failure else { throw Problem.succeededUnexpectedly }
        let failed = clock.now
        let analysis = try await client.analyze(sample(revision: 1))
        let recovered = clock.now
        return RecoveryReport.Round(
            failure: failure, secondsToFail: (failed - started).seconds,
            secondsToRecover: (recovered - failed).seconds, processIDBefore: before,
            processIDAfter: try await client.status().processID, peopleAfter: analysis.people.count)
    }

    private static func measured(
        _ name: String, _ snapshot: Snapshot, _ client: EngineClient
    ) async throws -> AnalysisReport.Run {
        let started = ContinuousClock.now
        // Asked for without the client's own filter, to see whether that ever
        // has anything to remove; then filtered, as the client would.
        let raw: Analysis = try await client.perform(
            "analyze", payload: AnalyzePayload(snapshot: snapshot), limit: .seconds(300))
        let analysis = raw.current(in: snapshot)
        let seconds = (ContinuousClock.now - started).seconds
        let status = try await client.status()
        let words = snapshot.sections.flatMap(\.blocks).reduce(0) {
            $0 + $1.text.split(whereSeparator: \.isWhitespace).count
        }
        return AnalysisReport.Run(
            name: name, words: words, seconds: seconds, footprintBytes: status.footprintBytes,
            peakFootprintBytes: status.peakFootprintBytes, people: analysis.people.count,
            places: analysis.places.count, facts: analysis.facts.count, dialogue: analysis.dialogue.count,
            events: analysis.events.count, warnings: analysis.warnings.count, spans: raw.spanCount,
            matchingSpans: analysis.spanCount)
    }

    /// A few invented lines, enough for every stage of the engine to run.
    private static func sample(revision: Int64) -> Snapshot {
        let lines = [
            "“The boat is late,” said Ruth.",
            "🙂 Nobody answered, so Ruth walked to the window and looked out at the harbour.",
            "“Then we wait,” Ruth said. The others watched Ruth fold the map.",
        ]
        return snapshot(project: "sample", revision: revision, sections: [lines])
    }

    /// Reads a text from the bundle: one paragraph per line, chapters after "#".
    private static func text(_ name: String, project: String) throws -> Snapshot {
        guard let url = Bundle.main.url(forResource: name, withExtension: "txt"),
            let contents = try? String(contentsOf: url, encoding: .utf8)
        else { throw Problem.missingText(name) }
        var sections: [[String]] = [[]]
        for line in contents.split(separator: "\n") {
            if line.hasPrefix("# ") {
                sections.append([])
            } else {
                let unmarked = line.replacing(/\{[pl]:[^|]+\|([^}]+)\}/) { $0.output.1 }
                sections[sections.count - 1].append(String(unmarked))
            }
        }
        return snapshot(project: project, revision: 1, sections: sections.filter { !$0.isEmpty })
    }

    private static func snapshot(project: String, revision: Int64, sections: [[String]]) -> Snapshot {
        Snapshot(
            projectID: project, scopeID: "all", revision: revision, language: "en-GB",
            sections: sections.enumerated().map { section, lines in
                Snapshot.Section(
                    id: "s\(section)", role: .story,
                    blocks: lines.enumerated().map { line, text in
                        Snapshot.Block(id: "s\(section)-\(line)", sceneID: "s\(section)", kind: "paragraph", text: text)
                    })
            })
    }
}

extension Duration {
    fileprivate var seconds: Double { self / .seconds(1) }
}
