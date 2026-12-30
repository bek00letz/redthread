import Foundation

/// Why the engine gave no answer. None of these harms the book: the engine only
/// ever holds a copy of the text.
public enum EngineError: Error, Equatable, Sendable {
    /// The request took longer than its limit and was stopped.
    case timedOut
    /// The engine stopped unexpectedly, was restarted, and stopped again.
    case crashed
    /// A newer version of the text has been sent, so this answer is not wanted.
    case superseded
    /// The service could not be reached at all.
    case unavailable
    /// The engine does not do this yet.
    case notSupportedYet
    /// The engine refused the request. The code is for logs.
    case refused(code: String)
    /// The answer was not one this version understands.
    case unreadableResponse
}
