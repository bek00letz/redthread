import Darwin
import Foundation
import HostReports
import Testing

/// One at a time: they share a service, and the measurements want the machine
/// to themselves.
@Suite(.serialized, .timeLimit(.minutes(15)))
struct EngineServiceTests {
    @Test func theShippingServiceAnswersAndHasNoFaults() throws {
        let report: InfoReport = try TestHost.run("info")
        #expect(report.engineRevision.count == 40)
        #expect(report.operations == ["analyze", "info"])
        #expect(report.faultAnswer == "unknownOperation")
    }

    @Test func aNovelIsReadAndEveryPlaceMatches() throws {
        let report: AnalysisReport = try TestHost.run("analyze")
        #expect(report.runs.count == 4)
        for run in report.runs {
            #expect(run.spans > 0)
            #expect(run.matchingSpans == run.spans, "\(run.name)")
        }
        let novel = report.runs[0]
        #expect(novel.words > 100_000)
        #expect(novel.people > 0 && novel.facts > 0 && novel.dialogue > 0 && novel.events > 0)

        let number = { (value: Double) in String(format: "%.1f", value) }
        let megabytes = { (bytes: UInt64) in number(Double(bytes) / 1_048_576) }
        let cores = ProcessInfo.processInfo.activeProcessorCount
        let memory = ProcessInfo.processInfo.physicalMemory / 1_073_741_824
        record(
            [
                "### Reading a text through the service (\(cores) cores, \(memory) GB)", "",
                "| Text | Words | Seconds | Memory after, MB | Peak so far, MB | People | Places | Facts | Dialogue | Events | Warnings |",
                "|---|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|",
            ]
                + report.runs.map {
                    "| \($0.name) | \($0.words) | \(number($0.seconds)) | \(megabytes($0.footprintBytes)) | \(megabytes($0.peakFootprintBytes)) | \($0.people) | \($0.places) | \($0.facts) | \($0.dialogue) | \($0.events) | \($0.warnings) |"
                })
    }

    @Test func aPanicInAWorkerIsSurvivedEveryTime() throws {
        let report: RecoveryReport = try TestHost.run("crash")
        #expect(report.rounds.count == 3)
        for round in report.rounds {
            #expect(round.failure == "crashed")
            #expect(round.processIDAfter != round.processIDBefore)
            #expect(round.processIDAfter != report.hostProcessID)
            #expect(round.peopleAfter > 0)
        }
        recordRecovery("A panic in a worker, twice in a row", report)
    }

    @Test func aRequestThatNeverEndsIsStopped() throws {
        let report: RecoveryReport = try TestHost.run("hang")
        let round = try #require(report.rounds.first)
        #expect(round.failure == "timedOut")
        #expect(round.secondsToFail < 5)
        #expect(round.processIDAfter != round.processIDBefore)
        recordRecovery("A request that never ends, limit 1 second", report)
    }

    @Test func aCancelledNovelMakesWayForTheNextRequest() throws {
        let report: RecoveryReport = try TestHost.run("cancel")
        #expect(report.rounds.count == 5)
        for round in report.rounds {
            #expect(round.failure == "cancelled")
            #expect(round.peopleAfter > 0)
            // Stopped by asking, not by ending the process.
            #expect(round.processIDAfter == round.processIDBefore)
        }
        recordRecovery("A novel, cancelled while parsing, then four times after it", report)
    }

    @Test func theServiceCannotReachTheNetworkOrFiles() throws {
        let listener = try LocalListener()
        defer { listener.close() }
        // A file anyone on this Mac may read.
        let report: ReachReport = try TestHost.run("reach", "127.0.0.1:\(listener.port)", "example.com", #filePath)
        #expect(report.sandboxed.map(\.kind) == ["tcp", "udp", "lookup", "file"])
        for attempt in report.sandboxed {
            #expect(!attempt.reached, "The sandboxed service got out: \(attempt.kind)")
        }
        // Without the sandbox every attempt works, so it is the sandbox that
        // stops them and not a mistake in the attempts.
        for attempt in report.unconfined {
            #expect(attempt.reached, "\(attempt.kind): \(attempt.problem ?? "")")
        }
        record(
            [
                "### Leaving the service", "", "| Attempt | Sandboxed | Problem reported | Without the sandbox |",
                "|---|---|---|---|",
            ]
                + zip(report.sandboxed, report.unconfined).map {
                    "| \($0.kind) | \($0.reached ? "reached" : "stopped") | \($0.problem ?? "") | \($1.reached ? "reached" : "stopped") |"
                })
    }

    @Test(arguments: ["engine", "engine-faults"])
    func theSandboxIsTheOnlyEntitlement(name: String) throws {
        let bundle = try TestHost.service(name)
        let result = try TestHost.launch(
            URL(filePath: "/usr/bin/codesign"), ["--display", "--entitlements", "-", "--xml", bundle.path])
        #expect(result.status == 0)
        let entitlements = try PropertyListSerialization.propertyList(from: result.output, format: nil)
        let granted = try #require(entitlements as? [String: Bool])
        #expect(granted == ["com.apple.security.app-sandbox": true])
    }

    private func recordRecovery(_ title: String, _ report: RecoveryReport) {
        record(
            ["### \(title)", "", "| Seconds until the app knew | Seconds until the next answer | New process |", "|--:|--:|---|"]
                + report.rounds.map {
                    String(
                        format: "| %.2f | %.2f | %@ |", $0.secondsToFail, $0.secondsToRecover,
                        $0.processIDAfter == $0.processIDBefore ? "no" : "yes")
                })
    }
}

/// Accepts connections on this Mac only, at a port the system picks.
private struct LocalListener {
    struct Failure: Error {}

    let descriptor: Int32
    let port: UInt16

    init() throws {
        descriptor = socket(AF_INET, SOCK_STREAM, 0)
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = UInt32(0x7F00_0001).bigEndian
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let descriptor = descriptor
        let ready = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, size) == 0 && listen(descriptor, 16) == 0
                    && getsockname(descriptor, $0, &size) == 0
            }
        }
        guard descriptor >= 0, ready else { throw Failure() }
        port = UInt16(bigEndian: address.sin_port)
    }

    func close() { _ = Darwin.close(descriptor) }
}
