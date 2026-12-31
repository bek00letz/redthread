import Foundation
import ProjectModel

/// Finding and replacing in one window: what is looked for, what was found, and which place the author is at. The bar
/// above the page and the list of the whole project both show this, so they can't disagree.
@MainActor
public final class BookSearch {
    public typealias Place = ProjectSession.Place

    public enum Event: Hashable, Sendable {
        /// Something else is looked for, somewhere else, or in another way.
        case found
        /// The same as before, after the project changed.
        case followed
        /// Another place is the current one.
        case moved
        /// What replacing would do changed.
        case planned
        /// It takes long enough that the author should know, or it doesn't any more.
        case waiting
    }

    private let session: ProjectSession
    private let finder = BookFinder()
    /// Nil while nothing is open.
    public private(set) var scope: BookFinder.Scope?
    public private(set) var query = FindQuery()
    public private(set) var replacement = ""
    /// The author chose to take the words out. An empty field alone decides nothing.
    public private(set) var isRemoving = false
    public private(set) var isReplacing = false
    public private(set) var result = FindResult(FindQuery())
    /// What the author unticked in the list.
    public private(set) var leftOut: Set<FindMatch.ID> = []
    public private(set) var current: Int?
    /// What replacing would do now. Nil if it wasn't asked for, or nothing was said yet about what comes in place of the
    /// words.
    public private(set) var plan: ReplacePlan?
    public private(set) var isLate = false
    public private(set) var isAtWork = false

    /// Something to show anew.
    public var onChange: (Event) -> Void = { _ in }
    /// The page should show this place.
    public var onArrive: (FindMatch) -> Void = { _ in }

    /// Where the author was when they began, so that what is found first is near.
    private var start: Place?
    private var searching: Task<Void, Never>?
    /// The current place is a new one, which the page has to go to once it is found again.
    private var isArriving = false

    private static let late = Duration.milliseconds(500), rest = Duration.milliseconds(120)

    public init(_ session: ProjectSession) {
        self.session = session
        session.observe(self) { [weak self] _ in self?.projectDidChange() }
    }

    public var isOpen: Bool { scope != nil }
    public var currentMatch: FindMatch? { current.map { result.matches[$0] } }

    // MARK: Asking

    /// - Parameter place: where the author is.
    public func open(_ scope: BookFinder.Scope, at place: Place?, isReplacing: Bool = false) {
        let isNew = scope != self.scope
        self.scope = scope
        start = place
        if isReplacing != self.isReplacing { show(isReplacing: isReplacing) }
        guard isNew else { return }
        let project = session.project, finder = finder
        Task { await finder.prepare(project, scope) }
        current = nil
        leftOut = []
        search(.found)
    }

    public func close() {
        searching?.cancel()
        scope = nil
        result = FindResult(query)
        leftOut = []
        current = nil
        isLate = false
        isReplacing = false
        isRemoving = false
        plan = nil
        onChange(.found)
        let finder = finder
        Task { await finder.rest() }
    }

    /// Looks for something else, or in another way.
    public func look(for query: FindQuery) {
        guard query != self.query else { return }
        self.query = query
        leftOut = []
        if isOpen { search(.found) }
    }

    /// The author went to another section by themselves.
    public func pageChanged(to section: SectionID) {
        guard case .page(let old)? = scope, old != section else { return }
        scope = .page(section)
        start = Place(section: section, range: 0..<0)
        search(.found, goes: false)
    }

    private func projectDidChange() {
        guard isOpen, !query.isEmpty else { return }
        search(.followed, after: isArriving ? .zero : Self.rest)
    }

    private func search(_ event: Event, after pause: Duration = .zero, goes: Bool = true) {
        searching?.cancel()
        guard let scope else { return }
        let project = session.project, query = query, finder = finder
        searching = Task { [weak self] in
            if pause > .zero { try? await Task.sleep(for: pause) }
            if Task.isCancelled { return }
            let waiting = Task { [weak self] in
                try? await Task.sleep(for: Self.late)
                if !Task.isCancelled { self?.wait(true) }
            }
            let found = await finder.find(query, in: project, scope)
            waiting.cancel()
            guard let self, !Task.isCancelled, let found else { return }
            wait(false)
            take(found, event, goes: goes)
        }
    }

    private func wait(_ isLate: Bool) {
        guard self.isLate != isLate else { return }
        self.isLate = isLate
        onChange(.waiting)
    }

    private func take(_ new: FindResult, _ event: Event, goes: Bool) {
        let old = result, wasAt = currentMatch?.id
        // A search that was overtaken by another query still followed something else.
        let isSame = old.query == new.query && event == .followed
        result = new
        if isSame {
            leftOut = old.following(leftOut, to: new)
            current = wasAt.flatMap { old.following([$0], to: new).first }.flatMap(new.index)
        } else {
            leftOut = []
            current = nil
            if goes, case .page? = scope { current = nearest(to: start, isForward: true) }
        }
        plan = planned
        onChange(isSame ? .followed : .found)
        if isArriving || !isSame, let currentMatch { onArrive(currentMatch) }
        isArriving = false
    }

    // MARK: Going from one to the next

    /// - Parameter place: where the author is now, if they left the current one.
    public func step(_ isForward: Bool, from place: Place? = nil) {
        if result.matches.isEmpty { return }
        let count = result.matches.count
        if place == nil, let current {
            go(to: (current + (isForward ? 1 : count - 1)) % count)
        } else if let next = nearest(to: place ?? start, isForward: isForward) {
            go(to: next)
        }
    }

    public func go(to index: Int) {
        guard result.matches.indices.contains(index) else { return }
        current = index
        onChange(.moved)
        onArrive(result.matches[index])
    }

    /// The first one from a place on, or the last one before it. After the end it begins again.
    private func nearest(to place: Place?, isForward: Bool) -> Int? {
        if result.matches.isEmpty { return nil }
        guard let place, let section = session.project.sections[place.section] else { return 0 }
        let order = Dictionary(session.project.outline.all.enumerated().map { ($1, $0) }) { first, _ in first }
        let own = order[place.section] ?? 0
        if let chapter = result.chapters.first(where: { $0.id == place.section }) {
            let pages = PagePlaces(section)
            func position(_ index: Int) -> Int { pages.range(of: result.matches[index])?.lowerBound ?? -1 }
            let next = isForward ? chapter.matches.first { position($0) >= place.range.lowerBound }
                : chapter.matches.last { position($0) < place.range.lowerBound }
            if let next { return next }
        }
        let others = result.chapters.filter { isForward ? order[$0.id] ?? 0 > own : order[$0.id] ?? 0 < own }
        return isForward ? others.first?.matches.lowerBound ?? 0 : (others.last?.matches.upperBound ?? result.matches.count) - 1
    }

    // MARK: Replacing

    public func show(isReplacing: Bool) {
        guard isReplacing != self.isReplacing else { return }
        self.isReplacing = isReplacing && session.isEditable
        isRemoving = false
        planAnew()
    }

    public func replace(with words: String) {
        guard words != replacement else { return }
        replacement = words
        isRemoving = false
        planAnew()
    }

    /// Takes the words out, with nothing in their place. New words are the end of that.
    public func remove(_ isRemoving: Bool) {
        guard isRemoving != self.isRemoving, isReplacing, replacement.isEmpty else { return }
        self.isRemoving = isRemoving
        planAnew()
    }

    public func leaveOut(_ ids: some Sequence<FindMatch.ID>, _ isLeftOut: Bool) {
        if isLeftOut { leftOut.formUnion(ids) } else { leftOut.subtract(ids) }
        planAnew()
    }

    private func planAnew() {
        plan = planned
        onChange(.planned)
    }

    private var planned: ReplacePlan? {
        guard isReplacing, isRemoving || !replacement.isEmpty else { return nil }
        return ReplacePlan(result, with: replacement, leftOut: leftOut)
    }

    /// Replaces the current one and goes on to the next. If the author isn't at one, it only goes there.
    /// - Parameter place: where the author is now, if they left the current one.
    public func replaceCurrent(undoName name: String, from place: Place? = nil) throws(VersionFailure) {
        guard let plan, place == nil, let current, let match = currentMatch, !plan.isAlreadySo(match) else { return step(true, from: place) }
        let next = result.matches.count > 1 ? (current + 1) % result.matches.count : nil
        let selection = currentPlace
        isArriving = next != nil
        do {
            // The next one is the current one before the text changes, so that it is followed to where it goes.
            self.current = next
            try session.replace(match, in: plan, undoName: name, at: selection)
        } catch {
            self.current = current
            isArriving = false
            throw VersionFailure(error)
        }
    }

    private var currentPlace: Place? {
        guard let match = currentMatch, let section = session.project.sections[match.text.section],
              let range = PagePlaces(section).range(of: match) else { return nil }
        return Place(section: section.id, range: range)
    }

    /// Replaces everything that is ticked.
    /// - Parameter name: what Undo calls it, given how many there are.
    /// - Returns: how many.
    @discardableResult
    public func replaceAll(undoName name: (Int) -> String, keeping version: String) async throws(VersionFailure) -> Int {
        guard let plan, plan.count > 0, !isAtWork else { return 0 }
        isAtWork = true
        onChange(.planned)
        defer {
            isAtWork = false
            onChange(.planned)
        }
        do {
            try await session.replaceAll(plan, undoName: name(plan.count), keeping: version)
        } catch {
            throw VersionFailure(error, file: session.package.location)
        }
        return plan.count
    }
}
