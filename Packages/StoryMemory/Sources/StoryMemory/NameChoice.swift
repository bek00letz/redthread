import Foundation
import ProjectModel

/// Decides from the whole book which words with a capital are names, and what of. Without a model, so it says less than one.
///
/// Kept are words that are used as names more than once, or once in a way that only a name is: "said Mara", "Dr. Thole",
/// "Sallow Road". What is left over is in `passedOver` and goes nowhere else.
struct NameChoice: Sendable {
    /// Every name, and what it names, as far as the text shows it.
    private(set) var kinds: [String: FoundKind] = [:]
    /// Looked like a name, but not enough.
    private(set) var passedOver: [String] = []
    /// "Poor Nell" is Nell.
    private var shortened: [String: String] = [:]
    /// "Wardens of the North" and the like that are one name in this book.
    private var phrases: Set<String> = []

    /// - Parameters:
    ///   - passages: what each passage of one language shows.
    ///   - ordinary: words the book also writes without a capital.
    init(_ passages: [NameFinder.Look], language: String, ordinary: Set<String>) {
        let rules = NameLanguage.of(language)
        var signs: [String: NameFinder.Signs] = [:], halved: [String: NameFinder.Phrase] = [:]
        for passage in passages {
            for (key, new) in passage.names { signs[key] = signs[key].map { $0 + new } ?? new }
            for (key, new) in passage.phrases { halved[key] = halved[key].map { $0 + new } ?? new }
        }
        // Halves that stand alone somewhere are names of their own there. Otherwise they only are where the whole isn't one.
        let alone = Set(signs.keys)
        phrases = Set(halved.keys.filter { Self.isOne($0, halved[$0]!, rules, ordinary, alone) })
        for (key, phrase) in halved {
            for (half, new) in phrase.halves where !phrases.contains(key) || alone.contains(half) { signs[half] = signs[half].map { $0 + new } ?? new }
        }

        // Only ever at the beginning of a sentence, and its first word is an ordinary one: "Frayed Mara", if there is such a thing.
        for key in signs.keys.sorted() {
            let words = key.split(separator: " ").map(String.init), found = signs[key]!
            // Without the small words of a language, any first word may be one, unless it is a name elsewhere.
            guard words.count > 1, found.inside + found.article + found.cue == 0, !rules.titles.contains(words[0].lowercased()),
                  ordinary.contains(words[0].lowercased()) || !rules.isKnown && signs[words[0]] == nil else { continue }
            // "Deep End" and "Long John Silver" are called that, as far as anybody can tell.
            let rest = words.dropFirst().joined(separator: " ")
            guard signs[rest] != nil else { continue }
            var moved = found
            (moved.inside, moved.opening) = (found.opening, 0)
            shortened[key] = rest
            signs[rest] = signs[rest].map { $0 + moved } ?? moved
            signs[key] = nil
        }

        for (key, found) in signs {
            // “Bloofer Lady” is meant as a name, unless the book writes all of it small as well.
            let isMeant = halved[key].map { $0.setApart > 0 && $0.halves.isEmpty && !key.split(separator: " ").allSatisfy { ordinary.contains($0.lowercased()) } } ?? false
            if isMeant || Self.isName(key, found, rules, ordinary) { kinds[key] = Self.kind(key, found) } else { passedOver.append(key) }
        }
        // "The Bingleys" are Bingley and the family.
        let families = kinds.keys.filter { key in
            key.hasSuffix("s") && signs[key]!.article > 0 && [1, 2].contains { kinds[String(key.dropLast($0))] != nil }
        }
        for key in families { kinds[key] = nil }
        passedOver += families
        settleKinds(rules)
        for key in phrases { kinds[key] = Self.kind(key, halved[key]!.signs) }
        let parts = Set(kinds.keys.flatMap { $0.split(separator: " ").map(String.init) })
        passedOver = passedOver.filter { kinds[$0] == nil && !parts.contains($0) }.sorted()
    }

    /// All of them, in a fixed order.
    var names: [Suggestion.Name] { kinds.sorted { $0.key < $1.key }.map { Suggestion.Name($0.key, as: $0.value) } }

    /// The names among those seen in one passage.
    func names(in passage: NameFinder.Look) -> [Suggestion.Name] {
        let halves = passage.phrases.filter { !phrases.contains($0.key) }.values.flatMap(\.halves.keys)
        let seen = Set((passage.names.keys + halves).map { shortened[$0] ?? $0 }).union(phrases.intersection(passage.phrases.keys))
        return seen.union(seen.compactMap { key in key.lastIndex(of: " ").map { String(key[key.index(after: $0)...]) } }).sorted()
            .compactMap { key in kinds[key].map { Suggestion.Name(key, as: $0) } }
    }

    /// Whether two halves with a small word between them are one name: "the Wardens of the North", and not "Tilda of Vell".
    private static func isOne(_ key: String, _ phrase: NameFinder.Phrase, _ rules: NameLanguage, _ ordinary: Set<String>, _ alone: Set<String>) -> Bool {
        let words = key.split(separator: " ").map(String.init), signs = phrase.signs
        guard let joint = words.firstIndex(where: rules.isJoint), joint > 0 else { return false }
        if phrase.setApart > 0 { return true }
        let head = words[joint - 1].lowercased()
        if rules.of.contains(words[joint]) {
            if rules.titles.contains(head) { return true }
            // Somebody has no article. Once, and with a first word the book also writes small, it may be anything: "the Angel of Death".
            return signs.article > 0 && (signs.total > 1 || max(signs.person, signs.place) >= 2 || !ordinary.contains(head))
        }
        // "The Hound and the Fox" comes back as it is. "The Kelpie and the Anchor" are two, who also come alone.
        return signs.article > 1 && phrase.halves.keys.allSatisfy { !alone.contains($0) }
    }

    private static func isName(_ key: String, _ signs: NameFinder.Signs, _ rules: NameLanguage, _ ordinary: Set<String>) -> Bool {
        let isSingle = !key.contains(" "), isOrdinary = isSingle && ordinary.contains(key.lowercased())
        let isShown = max(signs.person, signs.place) >= 2
        // "The Fenns" are a family and "the Huns" a people, not one more person. "The Alps" are where somebody is.
        if isSingle, key.hasSuffix("s"), signs.article > 0, signs.article * 3 > signs.total, signs.place < 2 { return false }
        if signs.cue > 1 || (signs.cue == 1 && signs.total > 1) { return true }
        if signs.cue == signs.total { return false }
        if rules.nounsHaveCapitals {
            // An article is what a noun has and a name has not.
            guard signs.article == 0 || signs.person > 2 else { return false }
            return signs.person > 2 || (signs.tagged > 1 || !isSingle && signs.tagged == 1) && signs.tagged * 3 >= signs.total * 2
        }
        if !isSingle { return signs.inside > 0 || signs.total > 1 || isShown || signs.tagged > 0 || rules.and.contains { key.contains(" \($0) ") } }
        if isOrdinary { return signs.inside > 0 && signs.person > 2 || signs.inside > 1 && isShown || signs.article > 1 && signs.place > 3 }
        if signs.inside > 0 { return signs.inside + signs.opening > 1 || isShown || signs.tagged > 0 }
        if signs.opening > 0 { return signs.tagged > 1 && signs.tagged * 2 >= signs.opening || signs.tagged > 0 && signs.person + signs.place > 0 }
        return isShown || signs.article > 1
    }

    /// The Mac often takes one kind for the other, places most of all. So it only decides where nothing else does, only for somebody,
    /// and only for a full name or if it says so again and again.
    private static func kind(_ key: String, _ signs: NameFinder.Signs) -> FoundKind {
        let person = signs.person, place = signs.place
        if max(person, place) >= 2, max(person, place) >= 2 * min(person, place) { return .known(person > place ? .person : .place) }
        if signs.taggedPerson > (key.contains(" ") ? 0 : 1), signs.taggedPerson >= 4 * (signs.tagged - signs.taggedPerson), person >= place { return .known(.person) }
        return .unknown
    }

    /// Part of somebody's name is somebody: "Mara" beside "Mara Voss", and "Tobias Fenn" beside "Mr. Fenn".
    private mutating func settleKinds(_ rules: NameLanguage) {
        func core(_ key: String) -> [String] { Array(key.split(separator: " ").map(String.init).drop { rules.titles.contains($0.lowercased()) }) }
        var people: Set<String> = []
        for (key, kind) in kinds where kind == .known(.person) { people.formUnion([core(key).first, core(key).last].compactMap(\.self)) }
        for (key, kind) in kinds where kind != .known(.person) {
            let words = core(key).map { $0.lowercased() }
            guard let first = words.first, !rules.isPlace(words.last!), !rules.placeOpenings.union(rules.places).contains(first) else { continue }
            if core(key).contains(where: people.contains) { kinds[key] = .known(.person) }
        }
        // "Mr. Darcy" is also Darcy.
        for (key, kind) in kinds where kind == .known(.person) && core(key).count == 1 && kinds[core(key)[0]] == nil { kinds[core(key)[0]] = .known(.person) }
    }
}
