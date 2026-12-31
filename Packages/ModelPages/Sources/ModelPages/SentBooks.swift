import Foundation
import Observation
import OnlineModels

/// Which books went where, from the helper's own notes. It is asked each time somebody looks.
@MainActor @Observable
final class SentBooks {
    /// A book and a service.
    struct Entry: Identifiable, Hashable {
        var book: Book
        var service: String
        var address: ServiceAddress
        /// The author's yes still holds.
        var isAllowed: Bool
        var lines: [SentLine]
        var words: Int { lines.reduce(0) { $0 + $1.words } }
        var id: String { "\(book.id) \(address)" }

        var below: String {
            let sum = words == 0 ? "nothing so far" : "\(words.formatted()) \(words == 1 ? "word" : "words") so far"
            return isAllowed ? "To \(service), \(sum)" : "No longer to \(service), \(sum)"
        }
    }

    private(set) var entries: [Entry]?
    private(set) var problem: String?
    @ObservationIgnored private let models: Models

    init(_ models: Models) { self.models = models }

    func look() async {
        // Nothing was ever sent, so the helper isn't even started for whoever only looks at the settings.
        guard models.hasAdded || !models.titles.isEmpty else { return }
        guard case .yeses(let yeses)? = try? await models.helper.send(.yeses(book: nil)), case .sent(let sent)? = try? await models.helper.send(.sent(book: nil)) else {
            if !Task.isCancelled { problem = "The list of what was sent can’t be read just now." }
            return
        }
        problem = nil
        struct Place: Hashable { var book: String, address: ServiceAddress }
        let allowed = Set(yeses.map { Place(book: $0.book, address: $0.address) }), lines = Dictionary(grouping: sent) { Place(book: $0.errand.book, address: $0.address) }
        entries = allowed.union(lines.keys).map { place in
            let known = lines[place]?.last?.service ?? models.choices.added.first { $0.service.address == place.address }?.service.name
                ?? Service.known.first { $0.address == place.address }?.name ?? place.address.url.host() ?? ""
            return Entry(
                book: Book(id: place.book, title: models.titles[place.book] ?? ""), service: known, address: place.address, isAllowed: allowed.contains(place),
                lines: SentLine.all(lines[place] ?? [])
            )
        }
        .sorted { ($0.book.title.lowercased(), $0.id) < ($1.book.title.lowercased(), $1.id) }
    }

    /// The yes is taken back. The list of what went stays.
    func stop(_ entry: Entry) async {
        if (try? await models.helper.send(.takeBack(book: entry.book.id, entry.address))) != .done { problem = "This Mac couldn’t note that. Check that there is room on the disk, and try again." }
        // Whatever is under way finds out with its next question. This only lets it be told at once where the reading is.
        models.goOn(entry.address)
        await look()
    }
}

/// What went on one day, for one job and to one model.
struct SentLine: Hashable, Identifiable {
    var day: Date
    var job: String
    var model: String
    var chapters: Int
    var questions: Int
    var words: Int
    var read: Int?
    var written: Int?
    var id: String { "\(day.timeIntervalSince1970) \(job) \(model)" }

    static func all(_ sent: [Sent], _ calendar: Calendar = .current) -> [SentLine] {
        struct Same: Hashable { var day: Date, job: String, model: String }
        func sum(_ numbers: [Int?]) -> Int? { numbers.contains { $0 != nil } ? numbers.reduce(0) { $0 + ($1 ?? 0) } : nil }
        return Dictionary(grouping: sent) { Same(day: calendar.startOfDay(for: $0.first), job: $0.errand.job, model: $0.model) }.map { same, lines in
            SentLine(
                day: same.day, job: Job(rawValue: same.job)?.name ?? "Something else", model: same.model, chapters: Set(lines.flatMap(\.errand.chapters)).count,
                questions: lines.reduce(0) { $0 + $1.questions }, words: lines.reduce(0) { $0 + $1.words }, read: sum(lines.map(\.used.read)), written: sum(lines.map(\.used.written))
            )
        }
        .sorted { ($1.day, $0.job, $0.model) < ($0.day, $1.job, $1.model) }
    }

    /// "Ties between people, 41 chapters"
    var title: String { chapters == 0 ? job : "\(job), \(chapters == 1 ? "1 chapter" : "\(chapters.formatted()) chapters")" }

    var below: String {
        var parts = ["\(words.formatted()) \(words == 1 ? "word" : "words") to \(model)"]
        if read != nil || written != nil { parts.append("\(((read ?? 0) + (written ?? 0)).formatted()) tokens, as the service counted") }
        return parts.joined(separator: " · ")
    }
}
