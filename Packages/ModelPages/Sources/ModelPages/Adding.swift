import Foundation
import LanguageModels
import Observation
import OnlineClient
import OnlineModels

/// Adding a model, from choosing a service to "It works". Three steps for whoever has a key: the service, the key, Add.
///
/// The key is only here while it is typed. Nothing shows it again, and it goes nowhere but to the helper and the keychain.
@MainActor @Observable
public final class Adding {
    public enum Stage: Hashable {
        /// Which service.
        case services
        /// The key and the model.
        case details
    }

    enum Check: Equatable {
        case nothingYet
        case looking
        case trying
        case works(TryOutResult)
        case problem(OnlineProblem)
        /// By how it begins, the key belongs to this service and not to the chosen one. It isn't sent.
        case keyOf(Service)
        /// The keychain didn't take it.
        case notKept
    }

    let services = Service.known
    /// Programs on this Mac, each with how it stands. Empty where nobody is to look for them.
    private(set) var programs: [(service: Service, standing: Standing)] = []
    /// When the author opened one from here.
    @ObservationIgnored private var opened: [ServiceAddress: ContinuousClock.Instant] = [:]
    private(set) var stage: Stage
    private(set) var service: Service?
    /// The author types the address of a service the app doesn't know.
    private(set) var isOther = false
    var name = "" { didSet { if name != oldValue { otherChanged() } } }
    var address = "" { didSet { if address != oldValue { otherChanged() } } }
    var key = "" { didSet { if key != oldValue { keyChanged() } } }
    /// There is one in the keychain, and the author doesn't want another.
    private(set) var usesKeptKey = false
    private(set) var found: [OnlineCard] = []
    private(set) var chosen: OnlineCard?
    private(set) var check = Check.nothingYet {
        didSet {
            switch check {
            case .problem, .notKept: startWithKey()
            default: break
            }
        }
    }
    /// Another number each time the field for the key is where the author goes on: when its page comes in, and after something
    /// went wrong. Nil while they begin somewhere else, with the name of a service the app doesn't know.
    private(set) var keyStart: Int? = 0
    @ObservationIgnored private var starts = 0
    private(set) var isAdding = false
    /// Only the key is changed, for models that are there already.
    let isReplacing: Bool

    @ObservationIgnored private let models: Models
    @ObservationIgnored private let onDone: () -> Void
    @ObservationIgnored private var working: Task<Void, Never>?

    public init(_ models: Models, onDone: @escaping () -> Void) {
        (self.models, self.onDone, stage, isReplacing) = (models, onDone, .services, false)
        programs = models.programs == nil ? [] : Service.onThisMac.map { ($0, .looking) }
    }

    /// For a key that stopped working, or that the author wants to change.
    public init(_ models: Models, newKeyFor model: AddedModel, onDone: @escaping () -> Void) {
        (self.models, self.onDone, stage, isReplacing) = (models, onDone, .details, true)
        (service, chosen, found) = (model.service, model.card, [model.card])
    }

    /// Nil where this Mac has none.
    var appleUse: String? { models.hasApple ? models.choices.doing(.names) == .apple ? "In use" : "Ready" : nil }

    // MARK: Programs on this Mac

    /// Looks as long as the list of services is on the screen, so a program that is opened meanwhile appears by itself. It only
    /// asks which models there are. None is loaded and nothing is downloaded.
    func lookAround(every pause: Duration = .seconds(3)) async {
        while !Task.isCancelled, stage == .services, !programs.isEmpty {
            for service in programs.map(\.service) {
                let reply = try? await models.helper.send(.models(service, nil))
                if Task.isCancelled { return }
                stand(service, standing(service, reply))
            }
            try? await Task.sleep(for: pause)
        }
    }

    private func standing(_ service: Service, _ reply: OnlineReply?) -> Standing {
        switch reply {
        case .models(let cards): return cards.isEmpty ? .empty : .models(cards)
        case .problem(.notOpen):
            // It may take a while, and may never come.
            if let time = opened[service.address], time.duration(to: .now) < .seconds(30) { return .opening }
            return service.program.map { models.programs?.isThere($0) == true } == true ? .closed : .missing
        case .problem(let problem): return .problem(problem)
        default: return .problem(.failed)
        }
    }

    private func stand(_ service: Service, _ standing: Standing) {
        guard let index = programs.firstIndex(where: { $0.service.address == service.address }), programs[index].standing != standing else { return }
        programs[index].standing = standing
    }

    /// Its models if there are any, or the program itself.
    func press(_ service: Service) {
        switch programs.first(where: { $0.service.address == service.address })?.standing {
        case .models(let cards):
            clear()
            (self.service, isOther, stage, keyStart) = (service, false, .details, nil)
            found = OnlineCard.sorted(cards, memory: memory)
            // Only chosen. It is loaded when the author says "Check".
            chosen = found.first
        case .closed, .empty:
            guard let program = service.program else { return }
            opened[service.address] = .now
            if programs.first(where: { $0.service.address == service.address })?.standing == .closed { stand(service, .opening) }
            Task { if await models.programs?.open(program) != true { opened[service.address] = nil } }
        case .looking, .opening, .missing, .problem, nil: break
        }
    }

    var memory: Int { models.programs?.memory ?? 0 }
    /// The chosen one is a program on this Mac, which has no key.
    var isProgram: Bool { service?.program != nil }

    /// It was closed when the model was to be tried.
    func openAndTry() {
        guard let service else { return }
        working?.cancel()
        check = .trying
        working = Task {
            await models.open(service)
            if !Task.isCancelled { again() }
        }
    }

    // MARK: What the author does

    func choose(_ service: Service?) {
        clear()
        (self.service, isOther, stage) = (service, service == nil, .details)
        guard let service else { return keyStart = nil }
        startWithKey()
        // Somebody who adds a second model of a service has given the key already.
        working = Task {
            let found: ServiceKey?
            do { found = try await models.keys.key(for: service.address) } catch {
                if error as? KeyProblem == .ofAnotherBuild, !Task.isCancelled, key.isEmpty { check = .problem(.keyOfAnotherBuild) }
                return
            }
            guard let found, !Task.isCancelled, key.isEmpty else { return }
            usesKeptKey = true
            await look(service, found)
        }
    }

    /// The key was pasted at the wrong service, and stays as it is.
    func chooseOwner() {
        guard case .keyOf(let owner) = check, !isReplacing else { return }
        let key = key
        choose(owner)
        self.key = key
    }

    func back() {
        clear()
        (stage, service, isOther) = (.services, nil, false)
    }

    /// Also when the window goes. Whatever was typed is gone, and nothing is asked any more.
    public func clear() {
        working?.cancel()
        (key, name, address, found, chosen, check, usesKeptKey, isAdding) = ("", "", "", [], nil, .nothingYet, false, false)
    }

    func useAnotherKey() {
        working?.cancel()
        (usesKeptKey, found, chosen, check) = (false, [], nil, .nothingYet)
    }

    func choose(_ id: String) {
        guard let card = found.first(where: { $0.id == id }), card != chosen else { return }
        chosen = card
        // Only looking through the list would load one after another.
        if isProgram { working?.cancel(); check = .nothingYet } else { again() }
    }

    /// Everything is there to be looked at. An address the author is still typing is somebody else's, and gets no key.
    var canCheck: Bool {
        switch check {
        case .nothingYet, .problem, .notKept: isProgram ? chosen != nil : usesKeptKey || typedKey != nil
        case .looking, .trying, .works, .keyOf: false
        }
    }
    var canAdd: Bool {
        guard case .works = check, chosen != nil else { return false }
        return !isAdding
    }

    /// The one main button, and Return: first it is looked at, and what works can be added.
    func go() { if canAdd { add() } else if canCheck { again() } }

    /// Only now does the key go anywhere.
    func again() {
        guard let service = currentService, usesKeptKey || keyOwner == nil else { return }
        working?.cancel()
        if isProgram {
            guard let chosen else { return }
            working = Task { await tryOut(chosen, service, nil) }
            return
        }
        check = .looking
        working = Task {
            let kept = usesKeptKey ? try? await models.keys.key(for: service.address) : typedKey
            if Task.isCancelled { return }
            guard let kept else { check = .problem(usesKeptKey ? .keyNotRead : .noKey); return }
            if let chosen, found.count > 1 || isReplacing { await tryOut(chosen, service, kept) } else { await look(service, kept) }
        }
    }

    func add() {
        guard canAdd, let service = currentService, let chosen, case .works(let result) = check else { return }
        isAdding = true
        let new = usesKeptKey || isProgram ? nil : typedKey
        working = Task {
            if let new {
                let before = try? await models.keys.key(for: new.address)
                if Task.isCancelled { return }
                do { try await models.keys.keep(new) } catch {
                    if !Task.isCancelled { (isAdding, check) = (false, .notKept) }
                    return
                }
                // The author changed their mind while the keychain took its time. Then it is as it was.
                if Task.isCancelled {
                    if let before { try? await models.keys.keep(before) } else { try? await models.keys.forget(new.address) }
                    return
                }
            }
            if !isReplacing { models.change { $0.add(AddedModel(chosen, at: service, isGoodForChapters: result.isGoodForChapters)) } }
            models.goOn(service.address)
            clear()
            onDone()
        }
    }

    public func cancel() {
        clear()
        onDone()
    }

    // MARK: What follows

    private func startWithKey() {
        starts += 1
        keyStart = starts
    }

    /// The service, also if its address is being typed.
    var currentService: Service? {
        if !isOther { return service }
        guard let address = ServiceAddress(address) else { return nil }
        if let known = Service.known(at: address) { return known }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return Service(name.isEmpty ? address.url.host() ?? address.description : name, at: address)
    }

    private var typedKey: ServiceKey? { currentService.flatMap { ServiceKey(key, for: $0.address) } }

    private func otherChanged() {
        guard isOther else { return }
        working?.cancel()
        (found, chosen, check) = ([], nil, keyOwner.map(Check.keyOf) ?? .nothingYet)
    }

    private func keyChanged() {
        working?.cancel()
        if !isReplacing { (found, chosen) = ([], nil) }
        check = keyOwner.map(Check.keyOf) ?? .nothingYet
    }

    /// Whose key was typed, if that is certain and it is somebody else's than whoever would get it.
    private var keyOwner: Service? { Service.owner(ofKey: key).flatMap { $0.address == currentService?.address ? nil : $0 } }

    private func look(_ service: Service, _ key: ServiceKey) async {
        check = .looking
        guard let reply = try? await models.helper.send(.models(service, key)), !Task.isCancelled else { return }
        switch reply {
        case .models(let cards) where !cards.isEmpty:
            (found, chosen) = (cards, cards[0])
            await tryOut(cards[0], service, key)
        case .problem(let problem): check = .problem(problem)
        default: check = .problem(.modelGone)
        }
    }

    private func tryOut(_ card: OnlineCard, _ service: Service, _ key: ServiceKey?) async {
        check = .trying
        let clock = ContinuousClock.now
        guard let reply = try? await models.helper.send(.tryOut(service, key, model: card)), !Task.isCancelled else { return }
        switch reply {
        case .answer(let answer, _): check = .works(TryOutResult(answer, after: clock.duration(to: .now)))
        case .problem(let problem): check = .problem(problem)
        default: check = .problem(.unreadable)
        }
    }

    // MARK: In words

    /// What it says below the model.
    var words: (title: String, text: String)? {
        let service = currentService?.name ?? "The service"
        switch check {
        case .nothingYet: return nil
        case .looking: return ("Looking which models there are…", "Only the key goes to \(service).")
        case .trying where isProgram && chosen?.mayBeHere == true: return ("Trying it…", "On a page we made up. \(service) loads the model first, so this can take a minute.")
        case .trying: return ("Trying it…", "On a page we made up. Nothing of yours is sent.")
        case .works(let result): return (result.isGoodForChapters ? "It works" : "It works, but not for ties and facts", result.words)
        case .keyOf(let owner): return ("This is a key for \(owner.name)", "You can tell by how it begins. It only works there, so it wasn’t sent.")
        case .notKept: return ("The key wasn’t kept", "Your Mac’s keychain didn’t take it, so nothing was added. Try Add again.")
        case .problem(let problem):
            guard let service = currentService else { return nil }
            let text = switch problem {
            // Here nothing goes on by itself.
            case .offline: "This Mac is offline. Try again when it is back."
            case .busy: "\(service.name) is busy just now. Try again in a moment."
            case .tooSlow: "\(service.name) is taking too long. Try again, or pick another model."
            case .noHelper, .failed: "\(service.name) can’t be reached. Try again in a moment."
            case .notOpen: service.program?.notOpen ?? "\(service.name) isn’t open."
            case .noRoom: "This Mac has too little memory free for \(chosen?.title ?? "it"). Close other apps and try again, or pick a smaller model."
            // These are about keys and sites. A program on this Mac has words of its own for them.
            case .modelGone where service.program != nil, .noCredit where service.program != nil: problem.words(service, model: chosen?.title ?? "It").text
            case .modelGone where chosen == nil: "\(service.name) offers no model with this key."
            case .modelGone: "\(chosen?.title ?? "It") is no longer offered. Pick another one."
            case .noCredit: "The key is right, but there is no credit left at \(service.name). Add some on their site, then try again."
            case .refused, .cutOff, .unreadable, .tooLong: "\(chosen?.title ?? "It") doesn’t answer in a way that can be used. Pick another one."
            default: problem.words(service, model: chosen?.title ?? "models").text
            }
            return ("That didn’t work", text)
        }
    }

    /// A page that helps, such as the one where credit is added.
    var page: URL? {
        guard case .problem(let problem) = check, let service = currentService else { return nil }
        for case .open(let page) in problem.words(service, model: "").steps { return page }
        return nil
    }
}

/// What came back for the page we made up.
struct TryOutResult: Equatable {
    /// How many ties it said in the right form, of people who are there, with a quote that stands in the page.
    var ties = 0
    var madeUp = 0
    var time: Duration

    init(_ answer: String, after time: Duration) {
        self.time = time
        for line in AnswerLines.read(answer) {
            let parts = line.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 4 else { continue }
            let isThere = [parts[0], parts[2]].allSatisfy { Quote.find($0, in: TryOut.page) != nil } && Quote.find(parts[3], in: TryOut.page) != nil
            if isThere { ties += 1 } else { madeUp += 1 }
        }
    }

    /// The page has three. Whoever finds two and makes up none can be asked about a book.
    var isGoodForChapters: Bool { ties >= 2 && madeUp == 0 }

    var words: String {
        let seconds = max(Int(time / .seconds(1)), 1), took = seconds == 1 ? "a second" : "\(seconds.formatted()) seconds"
        let start = "Tried on a page we made up, in \(took)."
        let found = switch (ties, madeUp) {
        case (0, 0): "It didn’t say who is what to whom, so ties and facts are left to plain rules."
        case (_, 1...): "Some of what it said isn’t in the page, so ties and facts are left to plain rules."
        case (1, _): "It found one tie of three, so ties and facts are left to plain rules."
        case (let ties, _): "It found \(ties.formatted()) ties, and every quote stands in the text."
        }
        return "\(start) \(found) Nothing of yours was sent."
    }
}
