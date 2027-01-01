import Foundation

/// A request on its way to the helper. The only shape in which a key can be encoded, and nobody outside this package can make one.
package enum Wire: Codable, Sendable {
    package struct Key: Codable, Sendable { var address: ServiceAddress; var secret: String }

    case models(Service, Key?)
    case tryOut(Service, Key?, model: OnlineCard)
    case ask(OnlineQuestion, Service, Key?, model: OnlineCard, errand: Errand)
    case sayYes(book: String, Service, words: Int, only: String?)
    case readOn(book: String, ServiceAddress, words: Int)
    case alsoThese(book: String, ServiceAddress, words: Int)
    case takeBack(book: String?, ServiceAddress)
    case yeses(book: String?)
    case sent(book: String?)
    /// The caller no longer waits for what it asked on this line. macOS tells the other side only after the answer is
    /// there, and until then the question would go on.
    case stop

    package init(_ request: OnlineRequest) {
        func packed(_ key: ServiceKey?) -> Key? { key.map { Key(address: $0.address, secret: $0.secret) } }
        self = switch request {
        case .models(let service, let key): .models(service, packed(key))
        case .tryOut(let service, let key, let model): .tryOut(service, packed(key), model: model)
        case .ask(let question, let service, let key, let model, let errand): .ask(question, service, packed(key), model: model, errand: errand)
        case .sayYes(let book, let service, let words, let only): .sayYes(book: book, service, words: words, only: only)
        case .readOn(let book, let address, let words): .readOn(book: book, address, words: words)
        case .alsoThese(let book, let address, let words): .alsoThese(book: book, address, words: words)
        case .takeBack(let book, let address): .takeBack(book: book, address)
        case .yeses(let book): .yeses(book: book)
        case .sent(let book): .sent(book: book)
        }
    }

    /// Nil if the key can't be one, and for `stop`.
    package var request: OnlineRequest? {
        /// Nil if there is one that can't be one. None at all is fine here, and the helper decides who needs one.
        func unpacked(_ key: Key?) -> ServiceKey?? {
            guard let key else { return .some(nil) }
            return ServiceKey(key.secret, for: key.address).map { .some($0) }
        }
        switch self {
        case .models(let service, let key): return unpacked(key).map { .models(service, $0) }
        case .tryOut(let service, let key, let model): return unpacked(key).map { .tryOut(service, $0, model: model) }
        case .ask(let question, let service, let key, let model, let errand): return unpacked(key).map { .ask(question, service, $0, model: model, for: errand) }
        case .sayYes(let book, let service, let words, let only): return .sayYes(book: book, service, words: words, only: only)
        case .readOn(let book, let address, let words): return .readOn(book: book, address, words: words)
        case .alsoThese(let book, let address, let words): return .alsoThese(book: book, address, words: words)
        case .takeBack(let book, let address): return .takeBack(book: book, address)
        case .yeses(let book): return .yeses(book: book)
        case .sent(let book): return .sent(book: book)
        case .stop: return nil
        }
    }

    package var isStop: Bool { if case .stop = self { true } else { false } }
}
