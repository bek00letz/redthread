import Foundation

/// Why there is no answer. The one list for every model and every job; any other error counts as `failed`.
///
/// The names are written into files on people's Macs, so none may change. An older build can't read a name it doesn't know,
/// so only `refused`, `unreadable` and `unsupportedLanguage` may be kept with a passage.
public enum ModelProblem: String, Error, Codable, Hashable, Sendable {
    /// None was given.
    case noModel
    /// This Mac can't run it.
    case notThisMac
    case switchedOff
    /// It is still being fetched.
    case downloading
    /// It can't be asked just now, for whatever reason. Asking again at once is no use.
    case unavailable
    case unsupportedLanguage
    /// It would not read this.
    case refused
    /// More than it can take at once.
    case tooLong
    case tooSlow
    /// The answer could not be understood.
    case unreadable
    case failed
    /// Not asked, because it was stopped or the model had stopped answering.
    case notAsked

    /// What any error means.
    public init(_ error: any Error) {
        self = error as? ModelProblem ?? (error is CancellationError ? .notAsked : .failed)
    }

    /// An answer in which nothing was understood. A model sometimes refuses in words instead of with an error.
    public init(notUnderstanding answer: String) {
        let answer = answer.lowercased().replacingOccurrences(of: "’", with: "'")
        self = ["sorry", "can't", "cannot", "unable to"].contains(where: answer.contains) ? .refused : .unreadable
    }

    /// Nothing can be asked at all, so it says nothing about the text.
    public var isWithoutModel: Bool {
        switch self {
        case .noModel, .notThisMac, .switchedOff, .downloading, .unavailable: true
        case .unsupportedLanguage, .refused, .tooLong, .tooSlow, .unreadable, .failed, .notAsked: false
        }
    }
}
