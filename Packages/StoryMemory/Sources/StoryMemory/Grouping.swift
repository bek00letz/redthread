import Foundation
import ProjectModel

/// Names thought to belong to one person or place. The first name is the main one, and every other name is
/// linked to it directly, never through a chain of guesses.
struct Group: Sendable {
    struct Link: Sendable {
        var form: Int
        var judgement: Judgement
    }

    var kind: FoundKind
    var links: [Link]
    var hits: [(form: Int, hit: Hit)]
    var isNamed = true
    /// Set when these mentions belong to one of several others, and nobody knows which.
    var isUndecided = false
}

/// Decides, for one world, which names belong together.
///
/// A name is joined to another only by a rule about how names are written. What a model claims can support a
/// rule, question it, or become a question. Alone it never joins anything.
struct Grouping {
    struct Ask {
        var group: Int
        var options: [Int]
        var reasons: [Reason]
    }

    let forms: Forms
    let rules: AuthorRules
    let kinds: [FoundKind]
    let opinions: [AuthorRules.Pair: Bool]
    let dates: (Hit) -> Set<String>
    private(set) var groups: [Group] = []
    private(set) var asks: [Ask] = []
    /// Names with a sign beside them that several people have them: "the other Ann", "Ann the younger".
    private(set) var marked: Set<Int> = []
    /// The chapters each name is written in.
    private let chapters: [Set<Int>]
    /// Trusted claims of a model that one name means the same as another.
    private var claims: Set<[Int]> = []

    init(
        forms: Forms, rules: AuthorRules, kinds: [FoundKind], suggestions: [Suggestion],
        opinions: [NameOpinion], dates: @escaping (Hit) -> Set<String>
    ) {
        self.forms = forms
        self.rules = rules
        self.kinds = kinds
        self.dates = dates
        chapters = forms.all.map { Set($0.hits.map { forms.blocks[$0.block].chapter }) }
        var pairs: [AuthorRules.Pair: Bool] = [:]
        for opinion in opinions {
            guard let one = Form(written: opinion.first)?.key, let two = Form(written: opinion.second)?.key else { continue }
            let pair = AuthorRules.Pair(one, two)
            // Two opinions that contradict each other count as doubt.
            pairs[pair] = (pairs[pair] ?? true) && opinion.areTheSame
        }
        self.opinions = pairs
        marked = Set(forms.all.indices.filter(isMarkedAsShared))
        for suggestion in suggestions { claims.formUnion(trustedClaims(in: suggestion)) }

        let present = forms.all.indices.filter { !forms.all[$0].hits.isEmpty || rules.names.contains(forms.all[$0].key) }
            .sorted { order($0) < order($1) }
        groupPeople(present.filter { kinds[$0] == .known(.person) })
        groupPlaces(present.filter { kinds[$0] == .known(.place) })
        groupUnknown(present.filter { kinds[$0] == .unknown })
        askAboutClaims()
        joinWhatTheAuthorJoined()
    }

    private func order(_ form: Int) -> (Int, Int, String) {
        let hit = forms.all[form].hits.first
        return (hit?.block ?? .max, hit?.first ?? .max, forms.all[form].key)
    }

    // MARK: People

    private mutating func groupPeople(_ people: [Int]) {
        func core(_ form: Int) -> [String] { forms.all[form].core }
        // Longest-known first: full names, then "Mrs. Lee", then "Ann", then "the captain".
        let full = people.filter { core($0).count > 1 }
        let titled = people.filter { core($0).count == 1 && !forms.all[$0].titles.isEmpty }
        let single = people.filter { core($0).count == 1 && forms.all[$0].titles.isEmpty }
        let titleOnly = people.filter { core($0).isEmpty }

        for form in full where !joinAuthors(form) {
            let name = core(form)
            func others(_ fits: ([String]) -> Bool) -> [Int] {
                candidates(for: form) { fits($0.core) && $0.core.count > 1 }
            }
            let sameName = others { $0 == name }
            let fuller = others { $0.first == name.first && $0.last == name.last && min($0.count, name.count) == 2 }
            if let group = sameName.first {
                attach(form, to: group, Judgement(.likely, [.withTitle]))
            } else if fuller.count == 1 {
                attach(form, to: fuller[0], Judgement(.likely, [.fullerName]))
            } else if !joinOtherAlphabet(form) {
                start(form)
            }
        }
        for form in titled where !joinAuthors(form) {
            let name = core(form)[0]
            let byFirst = candidates(for: form) { $0.core.count > 1 && $0.core.first == name }
            let bySurname = candidates(for: form) { $0.core.count > 1 && $0.core.last == name }
            if byFirst.count == 1, bySurname.isEmpty {
                attach(form, to: byFirst[0], Judgement(.likely, [.withTitle, .firstName]))
            } else if byFirst.isEmpty, bySurname.count == 1, isClaimed(form, bySurname[0]) {
                attach(form, to: bySurname[0], Judgement(.likely, [.withTitle, .surname]))
            } else {
                // "Mrs. Lee" may be Ann Lee, or her mother.
                ask(start(form), byFirst + bySurname, [.withTitle, .surname])
            }
        }
        var strangers: [Int] = []
        for form in single where !joinAuthors(form) {
            let name = core(form)[0]
            let options = candidates(for: form) { $0.core.contains(name) }
            if options.count > 1 {
                share(form, among: options)
            } else if let group = options.first {
                if groups[group].links.contains(where: { core($0.form).count > 1 && core($0.form).first == name }) {
                    attach(form, to: group, Judgement(
                        .likely, followsFullName(form, group) ? [.firstName, .usedInSameChapter] : [.firstName]
                    ))
                } else {
                    attach(form, to: group, Judgement(.likely, [.surname]))
                }
            } else {
                strangers.append(form)
            }
        }
        for form in strangers where !joinOtherAlphabet(form) { start(form) }
        for form in titleOnly where !joinAuthors(form) {
            let options = groups.indices.filter { isClaimed(form, $0) && allows(form, $0) }
            if options.count == 1, opinion(form, options[0]) == true {
                attach(form, to: options[0], Judgement(.likely, [.withTitle]))
            } else {
                let group = start(form)
                groups[group].isNamed = false
                ask(group, options, [.withTitle, .modelSuggests])
            }
        }
    }

    /// The strongest sign the text can give: the full name stands before the first name in the same chapter, and
    /// nothing speaks against it. "Lady Ann Lee" does not count: nobody calls her Ann, so Ann may be another.
    private func followsFullName(_ form: Int, _ group: Int) -> Bool {
        let name = forms.all[form]
        guard name.votes[.place] == nil, !marked.contains(form),
              let full = groups[group].links.map(\.form).first(where: {
                  forms.all[$0].titles.isEmpty && forms.all[$0].core.count > 1 && forms.all[$0].core.first == name.core.first
              }),
              !marked.contains(full), let introduced = forms.all[full].hits.first else { return false }
        return name.hits.contains { hit in
            let block = forms.blocks[hit.block]
            return block.chapter == forms.blocks[introduced.block].chapter && block.isEnglish
                && (hit.block, hit.first) > (introduced.block, introduced.first)
                && forms.doubt(about: hit, of: name, dates: dates(hit)) == nil
        }
    }

    /// Two people have this name. In a chapter where only one of them appears by a fuller name it is probably
    /// that one. Everywhere else it stays open.
    private mutating func share(_ form: Int, among options: [Int]) {
        var rest: [Hit] = []
        for hit in forms.all[form].hits {
            let chapter = forms.blocks[hit.block].chapter
            let here = options.filter { group in
                groups[group].links.contains { $0.form != form && chapters[$0.form].contains(chapter) }
            }
            if here.count == 1 {
                if !groups[here[0]].links.contains(where: { $0.form == form }) {
                    groups[here[0]].links.append(Group.Link(
                        form: form, judgement: Judgement(.likely, [.onlyOneInChapter, .severalShareThisName])
                    ))
                }
                groups[here[0]].hits.append((form, hit))
            } else {
                rest.append(hit)
            }
        }
        guard !rest.isEmpty else { return }
        let group = start(form)
        groups[group].hits = rest.map { (form, $0) }
        groups[group].isUndecided = true
        ask(group, options, [.severalShareThisName])
    }

    private func isMarkedAsShared(_ form: Int) -> Bool {
        guard !rules.onlyOne.contains(forms.all[form].key) else { return false }
        return forms.all[form].hits.contains { hit in
            let words = forms.blocks[hit.block].words
            guard forms.blocks[hit.block].isEnglish else { return false }
            if hit.first > 0, words[hit.first].continues(words[hit.first - 1]),
               LanguageRules.markersBefore.contains(words[hit.first - 1].key.lowercased()) { return true }
            var next = hit.last + 1
            func follows() -> Bool { next < words.count && ["", ","].contains(words[next].gap.trimmingCharacters(in: .whitespaces)) }
            guard follows() else { return false }
            if words[next].key == "the" { next += 1 }
            return follows() && LanguageRules.markersAfter.contains(words[next].key.lowercased())
        }
    }

    /// Whether an answer settles the mentions of a name in a group. "There is only one Ann" speaks of Ann Lee,
    /// who is an Ann, but not of someone the text only links to that name.
    func isSettled(_ form: Int, in group: Group) -> Bool {
        guard rules.settles(forms.all[form].key), let main = group.links.first,
              groups.count(where: { $0.links.contains { $0.form == form } }) == 1 else { return false }
        return group.links.contains { $0.form == form && $0.judgement == .author }
            || Set(forms.all[form].words).isSubset(of: forms.all[main.form].words)
    }

    // MARK: Places

    private mutating func groupPlaces(_ places: [Int]) {
        for form in places where !joinAuthors(form) && !joinOtherAlphabet(form) { start(form) }
    }

    // MARK: Neither, as far as anybody knows

    /// "Corrin" is Corrin Vale where the text knows her. Otherwise it stands alone: that a short name is the first name
    /// of a longer one holds for people, and nobody knows whether this is one.
    private mutating func groupUnknown(_ names: [Int]) {
        for form in names where !joinAuthors(form) {
            let options = forms.all[form].words.count == 1 ? candidates(for: form) { $0.core.contains(forms.all[form].words[0]) } : []
            if options.count > 1 {
                share(form, among: options)
            } else if let group = options.first {
                attach(form, to: group, Judgement(.likely, [groups[group].links.contains { forms.all[$0.form].core.first == forms.all[form].words[0] } ? .firstName : .surname]))
            } else if !joinOtherAlphabet(form) {
                start(form)
            }
        }
    }

    // MARK: All

    @discardableResult
    private mutating func start(_ form: Int) -> Int {
        let link = Group.Link(form: form, judgement: Judgement(.likely, [.mainName]))
        groups.append(Group(kind: kinds[form], links: [link], hits: forms.all[form].hits.map { (form, $0) }))
        return groups.count - 1
    }

    private mutating func attach(_ form: Int, to group: Int, _ judgement: Judgement) {
        var judgement = judgement
        if isClaimed(form, group) {
            judgement = judgement.adding(.modelSuggests)
        } else if groups.indices.contains(where: { $0 != group && isClaimed(form, $0) }) {
            judgement = judgement.lowered(to: .likely, because: .modelDisagrees)
        }
        switch opinion(form, group) {
        case true?: judgement = judgement.adding(.secondOpinionAgrees)
        case false?:
            // Only the strongest sign outweighs it.
            guard judgement.reasons.contains(.usedInSameChapter) else {
                ask(start(form), [group], judgement.reasons + [.secondOpinionDisagrees])
                return
            }
            judgement = judgement.lowered(to: .likely, because: .secondOpinionDisagrees)
        case nil: break
        }
        link(form, to: group, judgement)
    }

    private mutating func link(_ form: Int, to group: Int, _ judgement: Judgement) {
        groups[group].links.append(Group.Link(form: form, judgement: judgement))
        if groups[group].kind == .unknown { groups[group].kind = kinds[form] }
        groups[group].hits += forms.all[form].hits.map { (form, $0) }
    }

    /// Joins a name where the author said it belongs.
    private mutating func joinAuthors(_ form: Int) -> Bool {
        let key = forms.all[form].key
        let options = groups.indices.filter { group in
            fits(form, group) && allows(form, group)
                && groups[group].links.contains { rules.saysSame(key, forms.all[$0.form].key) }
        }
        guard options.count == 1 else { return false }
        link(form, to: options[0], .author)
        return true
    }

    /// Joins the same name in another alphabet. Names that only sound alike need the model's support too.
    private mutating func joinOtherAlphabet(_ form: Int) -> Bool {
        let name = compared(form)
        guard !name.isEmpty else { return false }
        var same: [Int] = [], close: [Int] = []
        for group in groups.indices where fits(form, group) && allows(form, group) {
            var best: LanguageRules.Likeness?
            for other in groups[group].links.map({ compared($0.form) }) where !other.isEmpty {
                let part = groups[group].kind == .known(.person) && name.count == 1 ? [other[0]] : other
                switch LanguageRules.likeness(name, part) {
                case .same?: best = .same
                case .close? where best == nil: best = .close
                default: break
                }
            }
            if best == .same { same.append(group) } else if best == .close { close.append(group) }
        }
        let options = same.isEmpty ? close : same
        guard !options.isEmpty else { return false }
        if options.count == 1, !same.isEmpty || isClaimed(form, options[0]) {
            attach(form, to: options[0], Judgement(.likely, [.otherAlphabet]))
        } else {
            ask(start(form), options, [.otherAlphabet])
        }
        return true
    }

    /// The words that tell one name from another. A title counts only for places: "St. Ives".
    private func compared(_ form: Int) -> [String] {
        let form = forms.all[form], isPlace = kinds[forms[form.key]!] == .known(.place)
        return isPlace ? form.words : form.core
    }

    /// Whether what is known about the two leaves room for them being one.
    private func fits(_ form: Int, _ group: Int) -> Bool {
        groups[group].kind == kinds[form] || groups[group].kind == .unknown || kinds[form] == .unknown
    }

    private func candidates(for form: Int, where fits: (Form) -> Bool) -> [Int] {
        groups.indices.filter { group in
            groups[group].kind == .known(.person) && allows(form, group)
                && groups[group].links.contains { $0.form != form && fits(forms.all[$0.form]) }
        }
    }

    private func allows(_ form: Int, _ group: Int) -> Bool {
        groups[group].links.allSatisfy { rules.allows(forms.all[form].key, forms.all[$0.form].key) }
    }

    private func opinion(_ form: Int, _ group: Int) -> Bool? {
        let found = groups[group].links.compactMap { opinions[AuthorRules.Pair(forms.all[form].key, forms.all[$0.form].key)] }
        return found.isEmpty ? nil : !found.contains(false)
    }

    private mutating func ask(_ group: Int, _ options: [Int], _ reasons: [Reason]) {
        let options = options.filter { allows(groups[group].links[0].form, $0) && $0 != group }
        if !options.isEmpty { asks.append(Ask(group: group, options: options, reasons: reasons)) }
    }

    // MARK: What the model claims

    /// Models sometimes file everyone in a passage under one person. Such an answer says nothing about who is who.
    private func trustedClaims(in suggestion: Suggestion) -> Set<[Int]> {
        var byIdentity: [Int: Set<Int>] = [:]
        for name in suggestion.names where name.form != .implied {
            guard let fuller = name.sameAs, let one = Form(written: name.written, form: name.form).flatMap({ forms[$0.key] }),
                  let two = forms.index(written: fuller), one != two, kinds[one] == kinds[two] else { continue }
            byIdentity[two, default: []].insert(one)
        }
        var result: Set<[Int]> = []
        for (identity, names) in byIdentity {
            let words = compared(identity)
            let unlike = names.filter { form in
                let name = compared(form)
                return !name.isEmpty && Set(words).isDisjoint(with: name)
                    && LanguageRules.likeness([name[0]], [words.first ?? ""]) == nil
            }
            for name in names where unlike.count < 3 || !unlike.contains(name) { result.insert([name, identity]) }
        }
        return result
    }

    private func isClaimed(_ form: Int, _ group: Int) -> Bool {
        groups[group].links.contains { claims.contains([form, $0.form]) || claims.contains([$0.form, form]) }
    }

    private mutating func askAboutClaims() {
        func name(_ claim: [Int]) -> String { claim.map { forms.all[$0].key }.joined(separator: "\n") }
        for claim in claims.sorted(by: { name($0) < name($1) }) {
            let homes = claim.map { form in groups.indices.filter { groups[$0].links.contains { $0.form == form } } }
            guard homes[0].count == 1, homes[1].count == 1 else { continue }
            let one = homes[0][0], two = homes[1][0]
            guard one != two, groups[one].kind == groups[two].kind, couldBeOne(one, two),
                  !asks.contains(where: { ($0.group == one && $0.options.contains(two)) || ($0.group == two && $0.options.contains(one)) }),
                  groups[one].links.allSatisfy({ allows($0.form, two) }) else { continue }
            ask(one, [two], [.modelSuggests])
        }
    }

    /// Two full names in one alphabet with nothing in common are two people, whatever a model says.
    /// "Holm" and "Holm Mill" are two places.
    private func couldBeOne(_ one: Int, _ two: Int) -> Bool {
        if groups[one].kind == .known(.place) {
            let left = compared(groups[one].links[0].form), right = compared(groups[two].links[0].form)
            if left.starts(with: right) || right.starts(with: left) { return false }
        }
        let first = groups[one].links.map { compared($0.form) }.filter { $0.count > 1 }
        let second = groups[two].links.map { compared($0.form) }.filter { $0.count > 1 }
        guard let left = first.first, let right = second.first,
              LanguageRules.alphabet(left[0]) == LanguageRules.alphabet(right[0]) else { return true }
        return left.first == right.first
    }

    // MARK: What the author joined

    private mutating func joinWhatTheAuthorJoined() {
        for pair in rules.same {
            guard let one = forms[pair.first], let two = forms[pair.second],
                  let kept = groups.firstIndex(where: { $0.links.contains { $0.form == one } }),
                  let other = groups.firstIndex(where: { $0.links.contains { $0.form == two } }), kept != other else { continue }
            var moved = groups[other]
            if let index = moved.links.firstIndex(where: { $0.form == two }) {
                moved.links[index].judgement = .author
            }
            let known = Set(groups[kept].links.map(\.form))
            // Other names keep the link they had to the two that the author joined.
            let old = groups[other].links.first { $0.form == two }?.judgement
            let oldMain = groups[kept].links[0].form == one ? .author : groups[kept].links.first { $0.form == one }?.judgement
            groups[kept].links += moved.links.filter { !known.contains($0.form) }.map { link in
                link.judgement.reasons == [.mainName] ? Group.Link(form: link.form, judgement: old ?? link.judgement) : link
            }
            groups[kept].hits += moved.hits
            if groups[kept].kind == .unknown { groups[kept].kind = moved.kind }
            groups[kept].isNamed = groups[kept].isNamed || moved.isNamed
            groups[kept].isUndecided = groups[kept].isUndecided && moved.isUndecided
            groups[other].links = []
            groups[other].hits = []
            asks = asks.compactMap { ask in
                let options = Set(ask.options.map { $0 == other ? kept : $0 }).sorted()
                let group = ask.group == other ? kept : ask.group
                // The answer settled this one.
                return options.contains(group) ? nil : Ask(group: group, options: options, reasons: ask.reasons)
            }
            // The main name is the fullest one that is really a name.
            let best = groups[kept].links.indices.max { left, right in
                score(groups[kept].links[left].form) < score(groups[kept].links[right].form)
            }
            if let best, best != 0, score(groups[kept].links[best].form) > score(groups[kept].links[0].form) {
                groups[kept].links.swapAt(0, best)
                groups[kept].links[best].judgement = oldMain ?? Judgement(.likely, [])
                groups[kept].links[0].judgement = Judgement(.likely, [.mainName])
            }
        }
    }

    private func score(_ form: Int) -> Int {
        forms.all[form].form == .name && !forms.all[form].core.isEmpty ? min(forms.all[form].core.count, 2) : 0
    }
}
