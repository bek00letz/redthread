import Foundation

/// Why a service gave no answer, as exactly as it can be told.
public enum OnlineProblem: Error, Codable, Hashable, Sendable {
    /// There is no key for this service.
    case noKey
    /// There may be one, and the keychain didn't hand it over.
    case keyNotRead
    /// Another build of the app kept it, signed by somebody else or by nobody. macOS keeps the two apart.
    case keyOfAnotherBuild
    case wrongKey
    /// The key is right and may not do this.
    case notAllowed
    case noCredit
    /// The author's own limit.
    case ownLimit
    /// The limit the service has for everybody like the author.
    case serviceLimit
    case offline
    /// This Mac is online, and nobody answers there.
    case nobodyThere
    /// The program on this Mac that has the model isn't running.
    case notOpen
    /// This Mac has too little memory free for the model.
    case noRoom
    /// Too fast, or too many others. Seconds to wait, if the service says so.
    case busy(wait: Double?)
    case tooSlow
    case refused
    case modelGone
    case tooLong
    /// The answer ends in the middle.
    case cutOff
    /// The answer has a shape nobody knows.
    case unreadable
    /// The author didn't say yes to sending this book there.
    case noYes
    /// Twice as many words went there as the author was shown.
    case amountReached
    /// The key belongs to another address, or the service sends the question on to one. It isn't followed there.
    case otherAddress
    /// What is sent has to be noted first, and that didn't work.
    case notNoted
    /// The helper itself didn't answer.
    case noHelper
    case failed

    /// Nobody is told to wait longer than a day. By then somebody has to look again anyway.
    public static let longestWait: Double = 86_400

    /// Asking again is no use before the author did something, so nothing more is asked.
    public var isStanding: Bool {
        switch self {
        case .noKey, .keyNotRead, .keyOfAnotherBuild, .wrongKey, .notAllowed, .noCredit, .ownLimit, .serviceLimit, .nobodyThere, .modelGone, .noYes, .amountReached, .otherAddress, .notNoted, .noRoom: true
        case .offline, .notOpen, .busy, .tooSlow, .refused, .tooLong, .cutOff, .unreadable, .noHelper, .failed: false
        }
    }

    /// What the author can do about it.
    public enum Step: Hashable, Sendable {
        case pasteKey, open(URL), anotherModel, goOn, showPassages, askForYes
        /// The program on this Mac.
        case openProgram
    }

    /// What it says where the job is. What was found stays, whatever it says.
    /// - Parameter gaveUp: it was tried several times, and now it waits for the author.
    /// - Parameter isAsked: the author asked themselves and waits. Nothing tries again or goes on without them.
    public func words(_ service: Service, model: String, gaveUp: Bool = false, isAsked: Bool = false) -> (text: String, steps: [Step]) {
        let name = service.name
        if isAsked, let words = whenAsked(service, model: model) { return words }
        if gaveUp, !isStanding {
            let text = switch self {
            case .busy: "\(name) is still busy. Choose Go on to try again."
            case .tooSlow: "\(name) still takes too long. Choose Go on to try again."
            default: "\(name) still can’t be reached. Choose Go on to try again."
            }
            return (text, [.goOn, .anotherModel])
        }
        func open(_ page: URL?) -> [Step] { page.map { [.open($0)] } ?? [] }
        // Where there is no key, these mean something else.
        if let program = service.program {
            switch self {
            case .wrongKey, .notAllowed: return (program.notAllowed, [.goOn, .anotherModel])
            case .noCredit: return ("\(model) runs online, and your plan at \(name) doesn’t cover it just now.", open(service.pricesPage) + [.goOn, .anotherModel])
            case .nobodyThere: return ("Something else answers where \(name) should, or it is an old version. Update \(name), or quit it and open it again.", [.goOn, .anotherModel])
            case .otherAddress: return ("\(name) wants to send this on to another address. Nothing goes there.", [.goOn, .anotherModel])
            case .modelGone: return ("\(model) isn’t in \(name) any more as you added it. Pick another, or add it again.", [.anotherModel])
            default: break
            }
        }
        switch self {
        case .notOpen: return ("\(service.program?.notOpen ?? "\(name) isn’t open.") Reading goes on by itself once it answers.", [.openProgram, .anotherModel])
        case .noRoom: return ("This Mac has too little memory free for \(model). Close other apps and choose Go on, or pick a smaller model.", [.goOn, .anotherModel])
        case .noKey: return ("There is no key for \(name).", [.pasteKey, .anotherModel])
        case .keyNotRead: return ("This Mac didn’t hand over the key for \(name). Choose Go on to be asked by macOS again, or paste a key.", [.goOn, .pasteKey])
        case .keyOfAnotherBuild:
            return ("Another version of this app keeps the key for \(name), and macOS doesn’t share it between them. Paste the key here too.", [.pasteKey, .anotherModel])
        case .wrongKey: return ("\(name) didn’t accept the key. It may have been deleted, or a part is missing.\(service.words?.wrongKey.map { " " + $0 } ?? "")", [.pasteKey])
        case .notAllowed:
            let helps = service.words?.notAllowed ?? "Make another one at \(name), for one workspace or project."
            return ("This key isn’t allowed to use \(model). \(helps)", open(service.keysPage) + [.pasteKey, .anotherModel])
        case .noCredit: return ("There is no credit left at \(name). Add some on their site, then choose Go on.", open(service.creditPage) + [.goOn, .anotherModel])
        case .ownLimit: return ("You reached the limit you set at \(name).", open(service.limitsPage) + [.goOn, .anotherModel])
        case .serviceLimit: return ("You reached what \(name) allows you for now. Their site says when it goes on.", open(service.limitsPage) + [.goOn, .anotherModel])
        case .offline: return ("This Mac is offline. Reading goes on when it is back.", [])
        case .nobodyThere: return ("Nobody answers at \(service.address.url.host() ?? name). Check the address.", [.goOn, .anotherModel])
        case .busy(let wait):
            let minutes = Int((min(max(wait ?? 60, 60), Self.longestWait) / 60).rounded(.up)), hours = (minutes + 59) / 60
            let time = minutes < 2 ? "a minute" : minutes <= 90 ? "\(minutes) minutes" : "\(hours) hours"
            return ("\(name) is busy. Trying again in \(time).", [])
        case .tooSlow: return ("\(name) is taking too long. Trying again in a minute.", [])
        case .refused: return ("\(model) wouldn’t read this. Plain rules read it.", [.showPassages, .anotherModel])
        case .modelGone: return ("\(model) is no longer offered. Pick another to go on.", [.anotherModel])
        case .tooLong: return ("This is more than \(model) can take at once.", [.anotherModel])
        case .cutOff, .unreadable: return ("The answers of \(model) can’t be used for this.", [.anotherModel])
        case .noYes: return ("Nothing of this book goes to \(name) before you say so.", [.askForYes])
        case .amountReached: return ("Twice as many words went to \(name) as you were told, so reading stopped.", [.askForYes])
        case .otherAddress: return ("\(name) wants to send this on to another address. Nothing goes there.", [.pasteKey, .anotherModel])
        case .notNoted: return ("This Mac couldn’t note what would be sent, so nothing was sent. Check that there is room on the disk.", [.goOn])
        case .noHelper, .failed: return ("\(name) can’t be reached. Trying again in a minute.", [])
        }
    }

    /// Only what reads differently from how it stands where the reading is.
    private func whenAsked(_ service: Service, model: String) -> (text: String, steps: [Step])? {
        let name = service.name
        return switch self {
        case .notOpen: (service.program?.notOpen ?? "\(name) isn’t open.", [.openProgram, .goOn, .anotherModel])
        case .offline: ("This Mac is offline, so nothing was sent.", [.goOn])
        case .busy: ("\(name) is busy. Wait a moment, then choose Go on.", [.goOn, .anotherModel])
        case .tooSlow: ("\(name) took too long.", [.goOn, .anotherModel])
        case .refused: ("\(model) wouldn’t help with these words.", [.anotherModel])
        case .cutOff, .unreadable: ("\(model) gave an answer the app can’t use.", [.goOn, .anotherModel])
        case .noHelper, .failed: ("\(name) can’t be reached.", [.goOn, .anotherModel])
        case .noKey, .keyNotRead, .keyOfAnotherBuild, .wrongKey, .notAllowed, .noCredit, .ownLimit, .serviceLimit, .nobodyThere, .noRoom, .modelGone, .tooLong,
             .noYes, .amountReached, .otherAddress, .notNoted: nil
        }
    }
}
