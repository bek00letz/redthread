import Foundation
import Testing
@testable import ProjectSession

/// What the author is told, and when. Letters stand for messages.
@Suite("Messages keep out of the way") @MainActor
struct MessageQueueTests {
    private let hands = WritingAttentionTests.Hands()
    private var attention: WritingAttention { hands.attention }
    private let queue: MessageQueue<String>

    init() {
        queue = MessageQueue(hands.attention) { $0.hasPrefix("losing") ? .losing : $0.hasPrefix("risk") ? .risk : .news }
    }

    @Test("News leaves at the first letter and is gone for good")
    func news() {
        var gone: [String] = [], shown: [String?] = []
        queue.onWrittenOver = { gone.append($0) }
        queue.onShow = { shown.append($0) }
        queue.messages = ["news 1"]
        #expect(queue.shown == "news 1")
        attention.wrote()
        #expect(queue.shown == nil && gone == ["news 1"])
        hands.pass(10)
        attention.turned()
        #expect(queue.shown == nil && shown == ["news 1", nil])
        queue.renew("news 1")
        queue.messages = ["news 1"]
        #expect(queue.shown == "news 1", "It happened again")
    }

    @Test("News that comes while the author writes, or only rests, waits until they turn to the app")
    func newsWaits() {
        attention.wrote()
        queue.messages = ["news 1"]
        #expect(queue.shown == nil)
        hands.pass(10)
        #expect(attention.state == .resting && queue.shown == nil)
        attention.turned()
        #expect(queue.shown == "news 1")
    }

    @Test("Words at risk wait for a pause, and then stay while the author writes on")
    func risk() {
        attention.wrote()
        queue.messages = ["risk 1", "news 1"]
        #expect(queue.shown == nil)
        hands.pass(6)
        #expect(queue.shown == "risk 1")
        attention.wrote()
        #expect(queue.shown == "risk 1")
        // It is solved, and another one is there. Neither moves anything while they write.
        queue.messages = ["risk 2"]
        #expect(queue.shown == "risk 1")
        queue.messages = []
        #expect(queue.shown == "risk 1")
        hands.pass(6)
        #expect(queue.shown == nil)
    }

    @Test("Words that are being lost are said at once, over everything else")
    func losing() {
        attention.wrote()
        queue.messages = ["losing 1", "risk 1"]
        #expect(queue.shown == "losing 1")
        hands.pass(6)
        attention.wrote()
        queue.messages = ["risk 1"]
        #expect(queue.shown == "losing 1")
        queue.messages = ["losing 2", "risk 1"]
        #expect(queue.shown == "losing 2")
        attention.turned()
        #expect(queue.shown == "losing 2")
        queue.messages = ["risk 1", "news 1"]
        #expect(queue.shown == "risk 1")
        queue.putAway("risk 1")
        #expect(queue.shown == "news 1")
    }

    @Test("A press puts a message away even while the author writes")
    func press() {
        queue.messages = ["risk 1"]
        attention.wrote()
        queue.putAway("risk 1")
        #expect(queue.shown == nil)
    }
}
