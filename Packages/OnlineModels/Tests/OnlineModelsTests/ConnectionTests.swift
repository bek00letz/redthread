import Foundation
@testable import OnlineClient
import OnlineHelper
import OnlineModels
import Testing
import XPC

/// The way between the app and its helper as macOS carries it, with both ends in this process and an invented network.
struct ConnectionTests {
    /// Answers only when it is stopped.
    struct Silence: Transport {
        let stopped: AsyncStream<Void>.Continuation
        func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            defer { stopped.yield() }
            try await Task.sleep(for: .seconds(60))
            throw URLError(.timedOut)
        }
    }

    @Test func everyRequestAndEveryAnswerGetsAcross() async throws {
        let network = InventedNetwork(.init(body: Invented.message("Wenna — “Corin”")))
        let helper = await helper(network)
        let listener = XPCListener { HelperListener.answer($0, with: helper) }
        defer { listener.cancel() }
        let line = HelperConnection(to: listener.endpoint)
        let key = Invented.key(Invented.anthropic), answer = OnlineReply.answer("Wenna — “Corin”", Used(read: 25, written: 7))

        #expect(try await line.send(Invented.ask(Invented.anthropic)) == .problem(.noYes))
        #expect(try await line.send(.sayYes(book: "book-1", Invented.anthropic, words: 1_000)) == .done)
        #expect(try await line.send(Invented.ask(Invented.anthropic)) == answer)
        #expect(try await line.send(.tryOut(Invented.anthropic, key, model: Invented.model)) == answer)
        #expect(try await line.send(.models(Invented.anthropic, key)) == .problem(.unreadable))
        #expect(try await line.send(.yeses(book: "book-1")) == .yeses([Yes(book: "book-1", address: Invented.anthropic.address, given: Invented.day, most: 2_000, gone: 8)]))
        guard case .sent(let lines, _) = try await line.send(.sent(book: "book-1")) else { return #expect(Bool(false)) }
        #expect(lines.map(\.words) == [8])
        #expect(try await line.send(.takeBack(book: "book-1", Invented.anthropic.address)) == .done)
        #expect(try await line.send(Invented.ask(Invented.anthropic)) == .problem(.noYes))
        #expect(network.sent.last?.value(forHTTPHeaderField: "Authorization") == "Bearer " + Invented.secret)
    }

    @Test func stoppingHangsUp() async throws {
        let begun = ContinuousClock.now
        let (stops, stopped) = AsyncStream<Void>.makeStream()
        let helper = Helper(Silence(stopped: stopped), InventedNotebook())
        let listener = XPCListener { HelperListener.answer($0, with: helper) }
        defer { listener.cancel() }
        let line = HelperConnection(to: listener.endpoint)
        _ = try await line.send(.sayYes(book: "book-1", Invented.anthropic, words: 1_000))
        let task = Task { try await line.send(Invented.ask(Invented.anthropic)) }
        try await Task.sleep(for: .milliseconds(200))
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        // The question to the service ends too, and not after a minute.
        for await _ in stops { break }
        #expect(ContinuousClock.now - begun < .seconds(30))
    }

    @Test func nobodyAnswers() async throws {
        let listener = XPCListener { $0.reject(reason: "Closed") }
        defer { listener.cancel() }
        #expect(try await HelperConnection(to: listener.endpoint).send(.yeses(book: "book-1")) == .problem(.noHelper))
    }
}
