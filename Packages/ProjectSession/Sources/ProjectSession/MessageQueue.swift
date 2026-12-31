import Foundation

/// How a message behaves towards someone who writes.
public enum MessageKind: Hashable, Sendable {
    /// Words are being lost at this moment. It comes in the middle of a word.
    case losing
    /// Words are at risk, or can't be written somewhere. They are safe for now, so it waits for a pause, and then stays.
    case risk
    /// Everything else. It comes only while the author looks at the app, and is gone for good at the first letter.
    case news

    var moment: WritingAttention.Moment {
        switch self {
        case .losing: .now
        case .risk: .pause
        case .news: .onApp
        }
    }
}

/// Which of several messages the author sees now. One at a time, the most important first, and never in the way of
/// someone who writes.
@MainActor
public final class MessageQueue<Message: Equatable> {
    /// Everything there is to say now, the most important first.
    public var messages: [Message] = [] { didSet { update() } }
    public private(set) var shown: Message?
    /// Shows a message in place of the last one, or none.
    public var onShow: (Message?) -> Void = { _ in }
    /// The author wrote on, and the news that was shown is put away.
    public var onWrittenOver: (Message) -> Void = { _ in }

    private let attention: WritingAttention
    private let kind: (Message) -> MessageKind
    private var putAway: [Message] = []

    public init(_ attention: WritingAttention, kind: @escaping (Message) -> MessageKind) {
        self.attention = attention
        self.kind = kind
        attention.observe(self) { [weak self] event in
            guard let self else { return }
            if event == .began, let shown, kind(shown) == .news {
                putAway.append(shown)
                onWrittenOver(shown)
            }
            update()
        }
    }

    /// It isn't shown again.
    public func putAway(_ message: Message) {
        putAway.append(message)
        update()
    }

    /// Something happened once more, so the same words are news again.
    public func renew(_ message: Message) { putAway.removeAll { $0 == message } }

    private func update() {
        let wanted = messages.first { !putAway.contains($0) && ($0 == shown || attention.allows(kind($0).moment)) }
        guard wanted != shown else { return }
        // What is solved goes with the pause, like everything that would move. Only worse news comes at once.
        if attention.state == .writing, let shown, !putAway.contains(shown), wanted.map(kind) != .losing { return }
        shown = wanted
        onShow(wanted)
    }
}
