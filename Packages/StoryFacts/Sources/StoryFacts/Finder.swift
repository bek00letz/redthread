import ProjectModel
import StoryMemory
import StoryTime

/// A phrase that says how somebody or something is, cut out by plain code. Its kind may still be open.
struct Phrase: Hashable, Sendable {
    var owner: Owner
    var about: EntityKind
    /// Nil when the words don't show it and a model has to say.
    var kind: FactKind?
    /// Words of the paragraph, by number.
    var words: ClosedRange<Int>
    /// What a model is asked about, such as "had a gold tooth", and which answers make sense. Nil when any does.
    var question: String
    var allowed: Set<FactKind>?
    var saying: Saying
    var isEarlier: Bool
    var kin: Kin?
}

/// Finds the phrases of one paragraph.
struct Finder {
    let pages: [Page]
    let number: Int
    let people: People
    /// Who wrote the letter this paragraph is part of.
    var writer: Who?
    /// Who speaks, from a script's cue.
    var cue: Who?
    /// Who says "I" outside speech. Until `Narration` knows more, that is somebody of this chapter alone.
    var narrator: Who? { didSet { if narrator != oldValue { speakers = findSpeakers() } } }

    var page: Page { pages[number] }
    private var tokens: [Token] { page.tokens }
    private var speakers: [Int: Who] = [:]
    private var found: [Phrase] = []

    init(pages: [Page], number: Int, people: People, writer: Who?, cue: Who?) {
        self.pages = pages
        self.number = number
        self.people = people
        self.writer = writer
        self.cue = cue
        narrator = .narrator(pages[number].section)
        speakers = findSpeakers()
    }

    mutating func read() -> [Phrase] {
        for index in tokens.indices {
            guard let saying = saying(at: index) else { continue }
            readTie(index, saying)
            readBodyPart(index, saying)
            readVerb(index, saying)
            readSense(index, saying)
            readBeside(index, saying)
            readAfter(index, saying)
            readThere(index, saying)
        }
        // The same words are found once. The first rule that took them knows best.
        var kept: [Phrase] = []
        for phrase in found where !kept.contains(where: {
            $0.words.overlaps(phrase.words) && $0.owner == phrase.owner && ($0.kind == phrase.kind || phrase.kind == nil && $0.words.contains(phrase.words))
        }) { kept.append(phrase) }
        return kept.sorted { $0.words.lowerBound < $1.words.lowerBound }
    }

    private func has(_ name: String, _ index: Int) -> Bool { page.has(name, index) }

    private func hasAny(_ names: [String], _ index: Int) -> Bool { names.contains { page.has($0, index) } }

    private func isBeen(_ index: Int) -> Bool { page.value("be", index) == "earlier" }

    /// Whether a word has an ending of the kind "going" ("singing") or "past" ("painted").
    private func ends(_ index: Int, _ kind: String) -> Bool {
        (page.language.words["ending"] ?? [:]).contains { $0.value == kind && tokens[index].key.count > $0.key.count + 2 && tokens[index].key.hasSuffix($0.key) }
    }

    /// "Very", "always", "particularly"
    private func isAdverb(_ index: Int) -> Bool { has("adverb", index) || tokens.indices.contains(index) && tokens[index].name == nil && ends(index, "how") }

    /// Whether two words stand side by side with nothing but a space or a hyphen between them.
    private func joins(_ index: Int) -> Bool {
        tokens.indices.contains(index) && index > 0 && tokens[index].stretch == tokens[index - 1].stretch
            && tokens[index].gap.allSatisfy { $0.isWhitespace || $0 == "-" }
    }

    /// "Narrow, freckled, slightly crooked": whether a word goes on with the describing words before a comma.
    private func joinsList(_ index: Int) -> Bool {
        guard tokens.indices.contains(index), index > 0, tokens[index].stretch == tokens[index - 1].stretch, tokens[index].gap == ", " else { return false }
        var next = index
        while isAdverb(next), joins(next + 1) { next += 1 }
        return [index - 1, next].allSatisfy { has("describing", $0) || has("colour", $0) }
    }

    private func text(_ words: ClosedRange<Int>) -> String { page.passage(words: words).quote.string }

    // MARK: How it is said

    /// Nil when nothing here is told as so: a dream, a condition, a question.
    func saying(at index: Int) -> Saying? {
        let stretch = page.stretches[tokens[index].stretch], all = page.stretch(of: index)
        guard stretch.telling != .imagined, !page.isAsked(index), ![.epigraph, .cue, .heading].contains(page.kind),
              !all.contains(where: { has("unreal", $0) }) else { return nil }
        if stretch.isQuoted { return .said(by: speakers[tokens[index].stretch]) }
        switch stretch.telling {
        case .letter: return page.kind == .letter ? .said(by: writer) : .said(by: nil)
        case .imagined: return nil
        case .spoken, .narrated, .remembered:
            if page.kind == .dialogue { return .said(by: cue) }
            let claims = all.filter { has("claim", $0) && !isTag($0) }
            for claim in claims {
                // "Varga lived there, and people said …": what stands before the "and" is still told. So is "he sang when he thought".
                if index < claim, (index..<claim).contains(where: { has("turn", $0) }) { continue }
                if index < claim, (index..<claim).contains(where: { has("and", $0) || tokens[$0 + 1].gap.contains(";") }) , isSubjectAfterAnd(index, claim) { continue }
                return .said(by: subject(of: claim).flatMap { if case .one(let who) = $0 { who } else { nil } })
            }
            // The rules for time found somebody's word where this table has none.
            let isTagged = all.contains { has("claim", $0) || has("speak", $0) }
            return stretch.telling == .spoken && !isTagged ? .said(by: nil) : .told
        }
    }

    /// Whether a "not" stands before some words that somebody else picked out: "tall" from "was not tall".
    func isDenied(_ first: Int) -> Bool {
        var at = first - 1
        while at >= 0, joins(at + 1), first - at < 5, !has("boundary", at) {
            if has("not", at) { return true }
            at -= 1
        }
        return false
    }

    /// Whether words that somebody else picked out are told as already past: "had been a baker", "used to smoke", "once".
    func isToldAsPast(_ words: ClosedRange<Int>) -> Bool {
        page.stretch(of: words.lowerBound).contains { has("earlier", $0) }
            || (max(page.stretch(of: words.lowerBound).lowerBound, words.lowerBound - 2)...words.upperBound).contains { isBeen($0) || has("used", $0) && has("to", $0 + 1) }
    }

    /// Whether the claim has a subject of its own after an "and": "and people said", not "or said she did".
    private func isSubjectAfterAnd(_ index: Int, _ claim: Int) -> Bool {
        guard let and = (index..<claim).last(where: { has("and", $0) || tokens[$0 + 1].gap.contains(";") }) else { return false }
        // "A thief, or so they said"
        return !has("so", and + 1) && claim - and > (has("be", claim - 1) ? 2 : 1)
    }

    /// "Said Mara" beside a quotation says who speaks. It is no claim of its own.
    private func isTag(_ index: Int) -> Bool {
        let all = page.stretch(of: index), stretch = tokens[index].stretch
        let isAfter = stretch > 0 && page.stretches[stretch - 1].isQuoted && index - all.lowerBound < 3
        let isBefore = stretch + 1 < page.stretches.count && page.stretches[stretch + 1].isQuoted && all.upperBound - index < 4
        return isAfter || isBefore
    }

    /// Whom somebody speaks to by name there, and who speaks: "Wait, Ilse!"
    func spokenTo() -> [(who: ItemID, by: Who?)] {
        tokens.indices.compactMap { index in
            guard let name = tokens[index].person, name.isSure, !tokens[index].isPossessive, page.stretches[tokens[index].stretch].isQuoted else { return nil }
            let isFirst = index == 0 || tokens[index - 1].stretch != tokens[index].stretch
            let next = index + 1 < tokens.count ? tokens[index + 1].gap : String(page.text.words(at: tokens[index].end..<page.text.utf16.count))
            guard isFirst || tokens[index].gap.hasPrefix(","), next.first.map(",!?.".contains) ?? false, !isFirst || !next.hasPrefix(".") else { return nil }
            return (name.item, speakers[tokens[index].stretch])
        }
    }

    /// Who speaks first and last in this paragraph, if anybody does.
    var turns: (first: Who?, last: Who?)? {
        let quoted = page.stretches.indices.filter { page.stretches[$0].isQuoted }
        return quoted.isEmpty ? nil : (speakers[quoted.first!], speakers[quoted.last!])
    }

    /// Who speaks in each stretch between quotation marks: whoever a "said" beside it names.
    private func findSpeakers() -> [Int: Who] {
        var result: [Int: Who] = [:]
        for index in tokens.indices where has("speak", index) && isTag(index) && !page.stretches[tokens[index].stretch].isQuoted {
            var who: Who?
            if joins(index + 1), !tokens[index + 1].isPossessive, let name = tokens[index + 1].person, name.isSure {
                who = .item(name.item)
            } else if index > 0, tokens[index - 1].stretch == tokens[index].stretch, case .one(let one)? = subject(of: index) {
                who = one
            } else if joins(index + 1), let group = page.value("subject", index + 1), case .one(let one)? = pronoun(group, index + 1) {
                who = one
            }
            guard let who else { continue }
            let stretch = tokens[index].stretch
            for beside in [stretch - 1, stretch + 1] where page.stretches.indices.contains(beside) && page.stretches[beside].isQuoted { result[beside] = who }
        }
        // Someone who goes on speaking in the same paragraph.
        var last: Who?
        for stretch in page.stretches.indices where page.stretches[stretch].isQuoted {
            if let who = result[stretch] { last = who } else { result[stretch] = last }
        }
        if let first = page.stretches.indices.first(where: { page.stretches[$0].isQuoted }), result[first] == nil,
           Set(result.values).count == 1 { result[first] = result.values.first }
        return result
    }

    /// Whether these words are who says something here: "said Mara", or "Mara said that Tom had left", where Tom isn't.
    /// - Parameter aloud: between quotation marks beside it.
    func isSaying(_ index: Int, aloud: Bool) -> Bool {
        guard let name = tokens[index].person else { return false }
        return page.stretch(of: index).contains { verb in
            guard has("speak", verb) || !aloud && has("claim", verb), !aloud || isTag(verb) else { return false }
            if verb + 1 == index, joins(index), isTag(verb) { return true }
            if case .one(.item(name.item))? = subject(of: verb) { return verb > index }
            return false
        }
    }

    // MARK: Whose it is

    func pronoun(_ group: String, _ index: Int) -> Owner? {
        switch group {
        case "he", "she": return people.who(group, at: index, of: pages, page: number)
        case "i":
            if page.stretches[tokens[index].stretch].isQuoted { return speakers[tokens[index].stretch].map(Owner.one) }
            if page.kind == .letter { return writer.map(Owner.one) }
            if page.kind == .dialogue { return cue.map(Owner.one) }
            return narrator.map(Owner.one)
        default: return nil
        }
    }

    /// Nil also for a name that may be of a person or of a place. Every fact is about one or the other, so it has none
    /// until the author says which.
    private func named(_ index: Int) -> Owner? {
        guard let name = tokens[index].name, case .known = name.kind else { return nil }
        return name.isSure ? .one(.item(name.item)) : .open([.item(name.item)])
    }

    /// Whether a word opens a clause, so that a name there does something and isn't done to.
    private func opensClause(_ index: Int) -> Bool {
        if isExcepted(index) { return false }
        // "He" and "she" are only ever the ones who do something.
        if page.value("subject", index).map({ ["he", "she", "i"].contains($0) }) ?? false { return true }
        var index = index
        // "Her brother Tobin was a baker": who he is to somebody belongs to his name.
        if tokens[index].person != nil, joins(index), has("kin", index - 1), let whose = possessor(before: index - 1) { index = whose.at }
        while index > page.stretch(of: index).lowerBound, joins(index), has("beforeName", index - 1) || has("article", index - 1) { index -= 1 }
        return index == page.stretch(of: index).lowerBound || !joins(index)
            || has("boundary", index - 1) && !hasAny(["like", "with"], index - 1)
    }

    /// "Everyone but Oskar", "unlike Oskar": what follows is not true of him, or not said of him.
    private func isExcepted(_ index: Int) -> Bool {
        var at = index - 1
        while joins(at + 1), has("article", at) || has("beforeName", at) || has("for", at) { at -= 1 }
        guard joins(at + 1) else { return false }
        if has("except", at) { return true }
        guard has("but", at) else { return false }
        // Up to a comma before the "but". "Everyone slept but Oskar had" is passed over as well.
        while joins(at) {
            at -= 1
            if has("everybody", at) { return true }
        }
        return false
    }

    /// Who a verb is about. Nil when that is somebody unnamed, several people, or not clear from the words.
    private func subject(of verb: Int) -> Owner? {
        let first = page.stretch(of: verb).lowerBound
        var index = verb - 1
        func skipSmallWords() {
            while index >= first, joins(index + 1), isAdverb(index) || has("not", index) || has("have", index) || has("do", index) || has("used", index) { index -= 1 }
        }
        skipSmallWords()
        guard index >= first else { return nil }
        if joins(index + 1), has("and", index) { return carriedOver(from: index) }
        if tokens[index + 1].gap.contains(",") {
            // "Tom, Ilse's brother, lived": what stands between two commas is passed over.
            guard let comma = (first..<index + 1).last(where: { $0 > first && tokens[$0].gap.contains(",") }), !has("subject", index),
                  owner(comma - 1) != nil, opensClause(comma - 1) else { return carriedOver(from: index + 1) }
            index = comma - 1
        }
        if page.value("subject", index) == "who" {
            // "Said Mara, who had red hair."
            return index > first ? named(index - 1).flatMap { tokens[index - 1].isPossessive ? nil : $0 } : nil
        }
        guard opensClause(index), let owner = owner(index), !isOneOfSeveral(index) else { return nil }
        return owner
    }

    /// A name or a pronoun that can do something.
    private func owner(_ index: Int) -> Owner? {
        guard !tokens[index].isPossessive || page.value("subject", index) != nil else { return nil }
        if let owner = named(index) { return owner }
        return page.value("subject", index).flatMap { $0 == "it" ? placeBefore(index) : pronoun($0, index) }
    }

    /// "Mara and Ilse"
    private func isOneOfSeveral(_ index: Int) -> Bool {
        index > 1 && has("and", index - 1) && tokens[index - 2].name != nil && joins(index) && joins(index - 1)
            || index + 1 < tokens.count && has("and", index + 1) && joins(index + 1) && index + 2 < tokens.count && tokens[index + 2].name != nil
    }

    /// "She was tall and had green eyes": the verb after the "and" has the subject before it, if no other subject came in between.
    private func carriedOver(from end: Int) -> Owner? {
        let first = page.stretch(of: end).lowerBound
        var subjects = (first..<end).filter { index in
            (tokens[index].name != nil && !tokens[index].isPossessive || has("subject", index)) && opensClause(index)
        }
        subjects.removeAll { page.value("subject", $0) == "who" }
        // A new clause after "and", "but" or a comma may have an unnamed subject: "and the man had". Only one clause is safe.
        guard subjects.count == 1, let index = subjects.first, !isOneOfSeveral(index),
              !(index + 1..<end).contains(where: { has("someone", $0) && !isPredicate($0) && beginsClause($0) || has("there", $0) }) else { return nil }
        return owner(index)
    }

    /// "And the old man had": whether somebody unnamed may be doing something here. After "than", "of" or a verb they don't.
    private func beginsClause(_ index: Int) -> Bool {
        var at = index
        while joins(at), hasAny(["article", "possessive", "describing", "colour", "beforeName", "number"], at - 1) { at -= 1 }
        return !joins(at) || has("boundary", at - 1) && !has("like", at - 1)
    }

    /// "Was a tall man" names nobody new.
    private func isPredicate(_ index: Int) -> Bool { !People.isStranger(page, index) }

    /// The place an "it" stands for: only if the sentence before is about that place.
    private func placeBefore(_ index: Int) -> Owner? {
        var before = page.stretch(of: index).lowerBound - 1
        while before >= 0 {
            let sentence = page.stretch(of: before)
            guard page.stretches[tokens[before].stretch].isQuoted == page.stretches[tokens[index].stretch].isQuoted else { return nil }
            var first = sentence.lowerBound
            while first < sentence.upperBound, has("article", first) { first += 1 }
            if tokens[first].place != nil, !tokens[first].isPossessive { return named(first) }
            guard page.value("subject", first) == "it" else { return nil }
            before = sentence.lowerBound - 1
        }
        return nil
    }

    /// Whether a word is somebody unnamed whom something belongs to: the daughter in "her daughter's hair", the keeper in
    /// "the chapel's keeper's lamp". What follows is theirs, whoever stands before.
    private func isSomebodyElses(_ index: Int) -> Bool {
        tokens[index].isPossessive && tokens[index].name == nil && !has("subject", index) && !has("there", index)
    }

    /// Whose a thing is, from the words right before it: "her brown", "Mara's old". Gives where the owner's words stand.
    /// Nil for "her daughter's black".
    private func possessor(before index: Int) -> (owner: Owner?, at: Int)? {
        var at = index - 1
        while at >= 0, joins(at + 1) || joinsList(at + 1), index - at < 7 {
            if isSomebodyElses(at) { return nil }
            if tokens[at].name != nil { return tokens[at].isPossessive ? (named(at), at) : nil }
            if let group = page.value("possessive", at) { return (pronoun(group, at), at) }
            guard !hasAny(["article", "preposition", "boundary", "be", "have", "state", "subject"], at) || has("and", at) else { return nil }
            at -= 1
        }
        return nil
    }

    // MARK: Taking a phrase

    /// `kind` nil asks a model, unless `isAsked` is false.
    private mutating func take(
        _ words: ClosedRange<Int>, of owner: Owner?, _ about: EntityKind, _ kind: FactKind?, _ saying: Saying, asking question: String? = nil,
        allowing allowed: Set<FactKind>? = nil, isEarlier: Bool = false, kin: Kin? = nil
    ) {
        guard let owner, !owner.candidates.isEmpty else { return }
        found.append(Phrase(
            owner: owner, about: about, kind: kind, words: words, question: question ?? text(words), allowed: allowed, saying: saying,
            isEarlier: isEarlier || page.stretch(of: words.lowerBound).contains { has("earlier", $0) }, kin: kin
        ))
    }

    /// The last word of a phrase that begins at a word.
    private func end(from start: Int, past allowed: String? = nil) -> Int {
        var last = start
        while joins(last + 1), !has("boundary", last + 1) || allowed.map({ has($0, last + 1) }) ?? false { last += 1 }
        while last > start, has("filler", last) { last -= 1 }
        return last
    }

    /// The same for a thing with several describing words: "a stout, well-grown girl", "a narrow, freckled, slightly crooked face".
    private func endOfThing(_ start: Int) -> Int {
        var last = end(from: start)
        while !(start...last).contains(where: isThing), joinsList(last + 1), case let more = end(from: last + 1), !(last + 1...more).contains(where: isThing),
              joinsList(more + 1) { last = more }
        let next = last + 1
        guard !(start...last).contains(where: isThing), tokens.indices.contains(next), tokens[next].stretch == tokens[start].stretch, tokens[next].gap == ", ",
              !hasAny(["article", "possessive", "subject", "boundary", "preposition"], next), tokens[next].name == nil else { return last }
        let more = end(from: next)
        return (next...more).contains(where: isThing) && !(next...more).contains(where: { has("be", $0) || has("have", $0) }) ? more : last
    }

    private func isNegated(_ range: Range<Int>) -> Bool { range.contains { has("not", $0) } }

    // MARK: Family

    /// "Her brother", "Pip's mother, Agnes Drace", "Tom, Ilse's brother".
    private mutating func readTie(_ index: Int, _ saying: Saying) {
        guard has("kin", index), let whose = possessor(before: index), !isNegated(whose.at..<index) else { return }
        var last = index
        // "Brother-in-law"
        while last + 1 < tokens.count, tokens[last + 1].gap == "-" { last += 1 }
        let isSpoken = page.stretches[tokens[index].stretch].isQuoted
        if last == index, index + 1 < tokens.count, tokens[index + 1].person != nil, !tokens[index].isPossessive,
           // In speech, a name after a comma may be who is spoken to.
           joins(index + 1) || !isSpoken && tokens[index + 1].gap == ", " && tokens[index + 1].stretch == tokens[index].stretch
           && (index + 2 >= tokens.count || !joins(index + 2)) { last = index + 1 }
        let isBeside = whose.at > 0 && tokens[whose.at].gap == ", " && tokens[whose.at - 1].person != nil && !tokens[whose.at - 1].isPossessive && !isSpoken
            && tokens[last].name == nil && (last + 1 >= tokens.count || !joins(last + 1))
        let kin = kin(isBeside ? named(whose.at - 1) : tokens[last].name != nil ? named(last) : nil, of: whose.owner, index)
        // Whose mother she is, where nobody is named and it isn't clear, is not worth a question.
        if case .open? = whose.owner, last == index || tokens[last].name == nil {} else { take(whose.at...last, of: whose.owner, .person, .ties, saying, kin: kin) }
        // "Tom, Ilse's brother" is about Tom as well.
        if isBeside {
            take(whose.at...last, of: named(whose.at - 1), .person, .ties, saying, kin: kin)
        } else if tokens[last].name != nil {
            take(whose.at...last, of: named(last), .person, .ties, saying, kin: kin)
        }
    }

    /// Who is named at a word, unless it is about somebody of theirs: "married to Tobin's brother".
    private func somebody(_ index: Int) -> Owner? { tokens.indices.contains(index) && joins(index) && !tokens[index].isPossessive ? named(index) : nil }

    /// Who is what to whom, if one of them is certain. Nobody is that to themselves.
    /// - Parameter word: where the word for it stands. "Brother-in-law" is one.
    private func kin(_ who: Owner?, of whose: Owner?, _ word: Int) -> Kin? {
        func certain(_ owner: Owner?) -> ItemID? { if case .one(.item(let id))? = owner { id } else { nil } }
        let who = certain(who), whose = certain(whose)
        guard who != whose else { return nil }
        var last = word
        while last + 1 < tokens.count, tokens[last + 1].gap == "-" { last += 1 }
        return Kin(who: who, whose: whose, word: last > word ? text(word...last) : page.value("kin", word) ?? tokens[word].key, isPlain: isPlain(word))
    }

    /// "Her elder brother" says what he is to her. "Her dear brother" says how somebody feels, and may be a friend or an in-law.
    private func isPlain(_ word: Int) -> Bool {
        var at = word - 1
        while at >= 0, joins(at + 1), tokens[at].name == nil, !hasAny(["possessive", "article", "be"], at) {
            guard hasAny(["whichOne", "describing", "colour", "number", "adverb", "and"], at) else { return false }
            at -= 1
        }
        return true
    }

    // MARK: Face and body

    /// "Her brown eyes", "Mara's eyes were green", "a scar on his left cheek".
    private mutating func readBodyPart(_ index: Int, _ saying: Saying) {
        guard has("bodyPart", index) || has("mark", index), !tokens[index].isPossessive, let whose = possessor(before: index),
              // "With his crooked nose, Oskar": `readBeside` knows whose.
              !isInOpeningWith(index) else { return }
        let before = whose.at + 1..<index
        if has("be", index + 1), joins(index + 1), !(joins(whose.at) && has("preposition", whose.at - 1)) {
            var start = index + 2
            while joins(start), isAdverb(start), !has("not", start) { start += 1 }
            if joins(start), !has("not", start), !has("like", start), !has("preposition", start), !ends(start, "going") {
                let last = endOfDescription(start)
                let isKnown = describes(start...last)
                take(index...last, of: whose.owner, .person, isKnown ? .looks : nil, saying, isEarlier: isBeen(index + 1))
            }
        }
        let own = before.filter { !has("passing", $0) && !has("and", $0) && !has("number", $0) && !has("adverb", $0) }
        if has("mark", index) {
            take(before.isEmpty ? index...index : before.lowerBound...index, of: whose.owner, .person, FactKind(name: ExactString(page.value("mark", index)!)), saying)
        } else if !own.isEmpty, !isNegated(before) {
            let isKnown = own.contains { has("colour", $0) || has("describing", $0) }
            take(before.lowerBound...index, of: whose.owner, .person, isKnown ? .looks : nil, saying)
        } else if has("beard", index), before.isEmpty, !isChanged(index) {
            take(index...index, of: whose.owner, .person, .looks, saying)
        }
        // "A scar on his left cheek", whatever the verb.
        var mark = whose.at - 1
        if joins(whose.at), has("preposition", mark), !has("with", mark) {
            mark -= 1
            if mark >= 0, joins(mark + 1), let kind = page.value("mark", mark) {
                var start = mark
                while start > 0, joins(start), !has("preposition", start - 1), !has("boundary", start - 1), !has("be", start - 1), !has("have", start - 1),
                      tokens[start - 1].name == nil, !has("article", start) { start -= 1 }
                take(start...index, of: whose.owner, .person, FactKind(name: ExactString(kind)), saying)
            }
        }
    }

    /// "Shaved his beard"
    private func isChanged(_ index: Int) -> Bool {
        page.language.contrasts.contains { contrast in
            page.value("bodyPart", index).map(contrast.things.contains) ?? false
                && page.stretch(of: index).contains { contrast.changedBy.contains(tokens[$0].key) }
        }
    }

    /// "Broad and brown": goes on over an "and" that joins another describing word.
    private func endOfDescription(_ start: Int) -> Int {
        var last = end(from: start)
        while joins(last + 1), has("and", last + 1), joins(last + 2), has("describing", last + 2) || has("colour", last + 2) { last = end(from: last + 2) }
        return last
    }

    /// Whether a phrase says how something looks: "tall", not "attached to these young men".
    private func describes(_ words: ClosedRange<Int>) -> Bool {
        words.prefix { !has("preposition", $0) || $0 == words.lowerBound }.contains { has("describing", $0) || has("colour", $0) }
    }

    // MARK: Verbs

    private mutating func readVerb(_ index: Int, _ saying: Saying) {
        if has("be", index), !has("possessive", index) {
            readBeing(index, saying)
        } else if page.language.has("shortBe", tokens[index].ending), has("subject", index) || tokens[index].name != nil && page.stretches[tokens[index].stretch].isQuoted {
            // "I'm a doctor", "he's a thief"
            guard !tokens[index].isPossessive || has("subject", index) else { return }
            readPredicate(index + 1, of: owner(index), saying, isEarlier: false)
        } else if has("became", index) {
            // Only jobs and family. "Became silent" passes.
            guard !(max(page.stretch(of: index).lowerBound, index - 3)..<index).contains(where: { has("not", $0) }) else { return }
            readKnownPredicate(index + 1, of: subject(of: index), saying, [.work, .ties])
        } else if has("have", index) {
            readHaving(index, saying)
        } else if has("born", index) {
            return
        } else if has("living", index) {
            // "Mended nets for a living"
            if index > 2, joins(index), has("article", index - 1), has("for", index - 2), let clause = clauseOwner(before: index - 2, in: page.stretch(of: index)) {
                take(clause.verb...index, of: clause.owner, .person, .work, saying)
            }
        } else {
            readState(index, saying)
        }
        readOften(index, saying)
    }

    private mutating func readBeing(_ index: Int, _ saying: Saying) {
        guard !has("there", index - 1), !has("not", index - 1) else { return }
        // "Had been": the "had" doesn't matter, but it says that this was earlier.
        let isEarlier = isBeen(index)
        if isEarlier, (max(0, index - 3)..<index).contains(where: { has("not", $0) && !has("never", $0) }) { return }
        if (max(0, index - 3)..<index).contains(where: { has("never", $0) && $0 >= page.stretch(of: index).lowerBound }) { return }
        readTogether(index, saying, isEarlier: isEarlier)
        readPredicate(index + 1, of: subject(of: index), saying, isEarlier: isEarlier)
    }

    /// What stands after "was", or right beside a name.
    private mutating func readPredicate(_ first: Int, of owner: Owner?, _ saying: Saying, isEarlier: Bool, isBeside: Bool = false) {
        var start = first
        while joins(start), isAdverb(start), !has("not", start) { start += 1 }
        guard let owner, joins(start) || isBeside, !has("not", start), !has("like", start), !has("called", start), !has("boundary", start) else { return }
        let about = kind(of: owner)
        if about == .person, has("passing", start) { return }
        func take(_ words: ClosedRange<Int>, _ kind: FactKind?) {
            self.take(words, of: owner, about, kind, saying, asking: "was " + text(words), isEarlier: isEarlier)
        }
        if has("born", start) {
            // "Born in Lisbon and raised in Turin"
            var at = start
            while about == .person, has("born", at) {
                let last = end(from: at)
                if joins(at + 2), has("in", at + 1), tokens[at + 2].name != nil || tokens[at + 2].isCapitalised && !has("calendar", at + 2) { take(at...last, .origin) }
                guard joins(last + 1), has("and", last + 1), joins(last + 2) else { return }
                at = last + 2
            }
            return
        }
        if has("single", start), about == .person { return take(start...start, .ties) }
        if has("married", start) {
            guard joins(start + 1), has("to", start + 1) else { return }
            return self.take(start...end(from: start), of: owner, about, .ties, saying, isEarlier: isEarlier, kin: kin(owner, of: somebody(start + 2), start))
        }
        if has("from", start) { return joins(start + 1) && tokens[start + 1].place != nil ? take(start...end(from: start), .origin) : () }
        // "Was singing" happens, and "was at the gate" passes.
        if ends(start, "going"), !has("describing", start) { return }
        if has("preposition", start) { return }
        if has("number", start) {
            if let measure = (start...end(from: start)).first(where: { has("measure", $0) }), about == .person { take(start...end(from: measure), .looks) }
            return
        }
        // "Was nine": ages are read by StoryTime.
        if tokens[start].key.first?.isNumber ?? false { return }
        if has("article", start) || has("possessive", start) || tokens[start].name != nil || has("job", start) || has("kin", start) {
            // "A tall woman with green eyes": what she has comes after what she is.
            let end = endOfThing(start), with = (start...end).first { has("with", $0) && $0 > start && $0 < end }
            let last = with.map { $0 - 1 } ?? end, head = headWord(start...last), words = start...last
            // "Greta was Hanna" says who she is, and "it was Hanna's" whose something is.
            guard tokens[head].name == nil else { return }
            if page.has("someone", head) || has("being", head) || has("kin", head) || has("job", head) {
                if about == .person {
                    if let whose = possessor(before: head), has("kin", head) {
                        // "He was Mara's brother" was taken as a tie of Mara's already, and is one of his.
                        self.take(whose.at...last, of: owner, .person, .ties, saying, kin: kin(owner, of: whose.owner, head))
                    } else if has("job", head) {
                        take(words, .work)
                    } else if has("kin", head) {
                        // "She was the sister of Tobin Hale."
                        self.take(words, of: owner, about, .ties, saying, isEarlier: isEarlier, kin: has("of", head + 1) ? kin(owner, of: somebody(head + 2), head) : nil)
                    } else {
                        let isKnown = (start...head).contains { has("describing", $0) || has("colour", $0) }
                        if head > start + 1 || last > head { take(words, isKnown ? .looks : nil) }
                    }
                }
            } else if about == .place, has("placeType", head) {
                take(words, .whatItIs)
            } else if !has("definite", start) {
                take(words, nil)
            }
            // "A narrow building, painted white"
            if about == .place, tokens.indices.contains(end + 1), tokens[end + 1].gap == ", ", ends(end + 1, "past") {
                let more = (end + 1)...self.end(from: end + 1)
                if more.contains(where: { has("colour", $0) }) { take(more, .look) }
            }
            readWith(with ?? end + 1, of: owner, about, saying, isEarlier)
            return
        }
        let last = endOfDescription(start), words = start...last
        // "Was all ears": nobody is a part of the body.
        if about == .person, has("bodyPart", start) { return }
        let isKnown = describes(words) && (about == .place || page.value("describing", start) != "thing")
        // "Small and dark, with grey eyes"
        if tokens.indices.contains(last + 1), tokens[last + 1].gap == ", " { readWith(last + 1, of: owner, about, saying, isEarlier) }
        if about == .place, let sense = words.compactMap({ page.value("sense", $0) }).first {
            take(words, FactKind(name: ExactString(sense)))
        } else if isKnown {
            take(words, about == .person ? .looks : .look)
        } else if about == .place {
            take(words, nil)
        } else if !ends(start, "past") {
            // "Rich in friends" says how somebody is, not whom or what they have.
            // "Was German" says where somebody is from. "Was Cleopatra" is a name.
            var allowed: Set<FactKind>?
            if words.contains(where: { has("preposition", $0) }) { allowed = [.looks, .body, .habits] }
            if words.allSatisfy({ tokens[$0].isCapitalised }) { allowed = [.origin] }
            self.take(words, of: owner, about, nil, saying, asking: "was " + text(words), allowing: allowed, isEarlier: isEarlier)
        }
    }

    private mutating func readWith(_ index: Int, of owner: Owner, _ about: EntityKind, _ saying: Saying, _ isEarlier: Bool) {
        guard has("with", index), tokens.indices.contains(index + 1), tokens[index].stretch == tokens[index - 1].stretch, joins(index + 1) else { return }
        readPieces(from: index + 1, of: owner, about, saying, verb: "had", isEarlier: isEarlier)
    }

    /// Whoever tells the story, or writes the letter, is a person.
    private func kind(of owner: Owner) -> EntityKind {
        if case .item(let item)? = owner.candidates.first { people.kinds[item] ?? .person } else { .person }
    }

    /// The thing itself in "a gold tooth in front": the last word before a preposition.
    private func headWord(_ words: ClosedRange<Int>) -> Int {
        let first = words.dropFirst().first { has("preposition", $0) } ?? words.upperBound + 1
        return max(words.lowerBound, first - 1)
    }

    private mutating func readHaving(_ index: Int, _ saying: Saying) {
        guard let owner = subject(of: index), !has("to", index + 1), !has("not", index + 1) else { return }
        guard joins(index + 1), !has("be", index + 1),
              // "Never had her mother's eyes", "did not have"
              !(max(page.stretch(of: index).lowerBound, index - 3)..<index).contains(where: { has("not", $0) && joins($0 + 1) }) else { return }
        var start = index + 1
        while joins(start), isAdverb(start), !has("not", start) { start += 1 }
        guard joins(start), !has("not", start), !has("be", start), !has("state", start), !has("preposition", start) else { return }
        let isThing = hasAny(["describing", "colour", "article", "number", "possessive", "bodyPart", "mark", "kin", "clothes"], start)
        if has("dye", start) {
            // "Had dyed it" says neither what nor how.
            guard (start...end(from: start)).contains(where: { has("colour", $0) || has("bodyPart", $0) }) else { return }
            take(start...end(from: start), of: owner, kind(of: owner), kind(of: owner) == .person ? .looks : .look, saying)
            return
        }
        // "Had come" is a verb, and "had red hair" is not.
        guard isThing || !has("participle", start) && !ends(start, "past") else { return }
        readPieces(from: start, of: owner, kind(of: owner), saying, verb: "had")
    }

    /// The things after "had" or "with", each on its own: "red hair", "and a coat that was too thin".
    private mutating func readPieces(
        from first: Int, of owner: Owner, _ about: EntityKind, _ saying: Saying, verb: String, isEarlier: Bool = false, default kind: FactKind? = nil
    ) {
        var start = first
        while tokens.indices.contains(start), start == first || tokens[start].stretch == tokens[first].stretch {
            var last = endOfThing(start)
            // "Small, bright eyes" and "long and thin fingers" are one thing.
            while joins(last + 1), has("and", last + 1), !(start...last).contains(where: { isThing($0) }), joins(last + 2) { last = end(from: last + 2) }
            var head = headWord(start...last)
            if let thing = (start...head).last(where: { isThing($0) }) { head = thing }
            let isCompared = joins(last + 1) && has("like", last + 1)
            readPiece(start...last, head, of: owner, about, saying, verb, isEarlier, isCompared, default: kind)
            // On to the next one, if it begins like a thing.
            var next = last + 1
            while joins(next), has("filler", next) { next += 1 }
            guard tokens.indices.contains(next), tokens[next].stretch == tokens[first].stretch, has("and", next) || tokens[next].gap == ", " else { return }
            if has("and", next) { next += 1 }
            guard tokens.indices.contains(next), joins(next) || tokens[next].gap == ", ",
                  hasAny(["article", "number", "describing", "colour", "bodyPart", "mark"], next) else { return }
            // "And his eyes were" begins something new.
            guard !(next...end(from: next)).contains(where: { has("be", $0) || has("have", $0) || has("state", $0) || has("subject", $0) || has("sense", $0) && has("smellVerb", $0) }) else { return }
            start = next
        }
    }

    private func isThing(_ index: Int) -> Bool { hasAny(["bodyPart", "mark", "kin", "clothes", "partOfPlace", "being", "job", "placeType"], index) }

    private mutating func readPiece(
        _ words: ClosedRange<Int>, _ head: Int, of owner: Owner, _ about: EntityKind, _ saying: Saying, _ verb: String, _ isEarlier: Bool,
        _ isCompared: Bool, default other: FactKind?
    ) {
        guard !isNegated(words.lowerBound..<words.upperBound + 1), !has("like", words.lowerBound), !has("subject", words.lowerBound),
              // "One above the other"
              words.count < 2 || !has("preposition", words.lowerBound + 1) else { return }
        let describes = (words.lowerBound...head).contains { has("describing", $0) || has("colour", $0) }
        // "She had her mother's green eyes" says how she looks. "She had her mother's coat" and "her daughter's hair cut" don't.
        if verb == "had", (words.lowerBound..<head).contains(where: { isSomebodyElses($0) || tokens[$0].isPossessive && tokens[$0].name != nil }) {
            guard head == words.upperBound, hasAny(["bodyPart", "mark"], head) else { return }
        }
        // "The look of someone", "the face of an angel" are comparisons.
        if about == .person, !describes, has("definite", words.lowerBound), has("of", head + 1) { return }
        var kind = other
        if about == .person {
            if has("bodyPart", head) {
                // "Eyes like a cat" says nothing by itself.
                let hasMore = (words.lowerBound..<head).contains { !has("article", $0) && !has("passing", $0) }
                guard describes || hasMore && !isCompared else { return }
                kind = describes ? .looks : nil
            } else if let value = page.value("mark", head) {
                kind = FactKind(name: ExactString(value))
            } else if has("kin", head) {
                // "Had met his brother": `readTie` knows whose.
                guard !(words.lowerBound...head).contains(where: { has("possessive", $0) || tokens[$0].isPossessive }) else { return }
                kind = .ties
            } else if has("clothes", head) {
                kind = .looks
            } else if isCompared, !describes {
                return
            }
        } else if let value = page.value("partOfPlace", head) {
            kind = FactKind(name: ExactString(value))
        }
        take(words, of: owner, about, kind, saying, asking: verb + " " + text(words), isEarlier: isEarlier)
    }

    /// "Lived above the shop", "wore gloves", "came from Lisbon", "worked as a baker", "walked with a limp".
    private mutating func readState(_ index: Int, _ saying: Saying) {
        if let value = page.value("state", index), let owner = subject(of: index), kind(of: owner) == .person,
           !(max(page.stretch(of: index).lowerBound, index - 2)..<index).contains(where: { has("not", $0) }) {
            let last = end(from: index)
            let isEarlier = index > 0 && (has("have", index - 1) || has("to", index - 1))
            switch value {
            case "home":
                // "Lived in the gatehouse", not "lived in so rational a manner"
                guard last > index + 1, has("place", index + 1), has("article", index + 2) || has("possessive", index + 2) || has("number", index + 2)
                    || tokens[index + 2].isCapitalised || tokens[index + 2].name != nil else { return }
                take(index...last, of: owner, .person, .home, saying, isEarlier: isEarlier)
            case "work":
                let isJob = has("as", index + 1), last = isJob ? end(from: index, past: "as") : last
                guard last > index + 1, has("workplace", index + 1) else { return }
                take(index...last, of: owner, .person, isJob ? .work : nil, saying, allowing: [.work], isEarlier: isEarlier)
            case "looks", "belongings":
                guard joins(index + 1), !has("preposition", index + 1), !has("boundary", index + 1) else { return }
                readPieces(from: index + 1, of: owner, .person, saying, verb: tokens[index].key, isEarlier: isEarlier, default: FactKind(name: ExactString(value)))
            case "body":
                take(index...last, of: owner, .person, .body, saying, isEarlier: isEarlier)
            default:
                guard last > index else { return }
                // "Carried her brother's bag"
                if value == "?belongings", (index + 1...last).contains(where: { isSomebodyElses($0) || tokens[$0].isPossessive && tokens[$0].name != nil }) { return }
                let allowed = Set(value.dropFirst().split(separator: " ").map { FactKind(name: ExactString(String($0))) })
                take(index...last, of: owner, .person, nil, saying, allowing: allowed, isEarlier: isEarlier)
            }
        } else if has("came", index), joins(index + 2), has("from", index + 1), tokens[index + 2].place != nil, let owner = subject(of: index), kind(of: owner) == .person {
            take(index...(index + 2), of: owner, .person, .origin, saying)
        } else if has("grew", index), joins(index + 3), has("up", index + 1), has("in", index + 2), let owner = subject(of: index) {
            take(index...end(from: index), of: owner, .person, .origin, saying)
        } else if has("mark", index), index > 2, joins(index), let owner = subjectOfMark(index) {
            // "Walked with a limp"
            var start = index
            while !has("with", start) { start -= 1 }
            take((start - 1)...end(from: index), of: owner, .person, FactKind(name: ExactString(page.value("mark", index)!)), saying)
        }
    }

    /// The subject of the verb right before "with a limp".
    private func subjectOfMark(_ index: Int) -> Owner? {
        var with = index - 1
        while with > 1, joins(with + 1), index - with < 4, !has("with", with) { with -= 1 }
        guard has("with", with), joins(with), joins(with + 1), !hasAny(["someone", "being", "be", "have", "clothes"], with - 1),
              tokens[with - 1].name == nil, ends(with - 1, "past") || has("state", with - 1) else { return nil }
        return subject(of: with - 1)
    }

    /// "He always drank his coffee from the saucer", "every morning she sang to the starling".
    private mutating func readOften(_ index: Int, _ saying: Saying) {
        guard has("often", index) || has("never", index) else { return }
        let sentence = page.stretch(of: index)
        if has("every", index) {
            // The clause around "every night". What comes after it is about the same thing.
            guard joins(index + 1), has("span", index + 1) else { return }
            if joins(index + 2), has("subject", index + 2) || tokens[index + 2].name != nil, let owner = owner(index + 2), kind(of: owner) == .person {
                take(index...end(from: index), of: owner, .person, .habits, saying)
            } else if let owner = clauseOwner(before: index, in: sentence) {
                take(owner.verb...end(from: index), of: owner.owner, .person, .habits, saying)
            }
            return
        }
        guard joins(index + 1), !has("be", index + 1), !has("have", index + 1), !has("article", index + 1), !has("preposition", index + 1),
              tokens[index + 1].name == nil, !has("claim", index + 1), !ends(index + 1, "going"), !has("describing", index + 1), !has("boundary", index + 1),
              index > sentence.lowerBound, !has("be", index - 1), !has("have", index - 1), !has("not", index - 1),
              let owner = subject(of: index + 1), kind(of: owner) == .person else { return }
        take(index...end(from: index), of: owner, .person, has("never", index) ? nil : .habits, saying, allowing: [.habits])
    }

    /// Who does what stands before a word, and where that begins: "he | sang every night", "he was old and | sang every night".
    private func clauseOwner(before index: Int, in sentence: ClosedRange<Int>) -> (owner: Owner, verb: Int)? {
        var at = index - 1
        if let and = (sentence.lowerBound..<index).last(where: { has("and", $0) && !isOneOfSeveral($0 + 1) }), and + 1 < index,
           tokens[and + 1].name == nil, !has("subject", and + 1), !has("article", and + 1), !has("possessive", and + 1) {
            return carriedOver(from: and).flatMap { kind(of: $0) == .person ? ($0, and + 1) : nil }
        }
        while at >= sentence.lowerBound, joins(at + 1), !has("boundary", at) || has("and", at) {
            if has("subject", at) || tokens[at].name != nil && !tokens[at].isPossessive, opensClause(at), !isOneOfSeveral(at) {
                guard at + 1 < index, !has("be", at + 1), let owner = owner(at), kind(of: owner) == .person else { return nil }
                return (owner, at + 1)
            }
            at -= 1
        }
        return nil
    }

    // MARK: Without a verb of its own

    /// What the words show without a model: "a retired judge", "a doctor". Anything else is passed over.
    private mutating func readKnownPredicate(_ start: Int, of owner: Owner?, _ saying: Saying, _ kinds: Set<FactKind>, isBeside: Bool = false) {
        guard tokens.indices.contains(start), hasAny(["article", "possessive", "job", "kin"], start) || tokens[start].isPossessive else { return }
        let before = found.count
        readPredicate(start, of: owner, saying, isEarlier: false, isBeside: isBeside)
        found = found[..<before] + found[before...].filter { $0.kind.map(kinds.contains) ?? false }
    }

    /// What stands beside a name: "Hanna, a retired judge, poured", "tall and thin, Oskar", "with his crooked nose, Oskar".
    private mutating func readBeside(_ index: Int, _ saying: Saying) {
        guard tokens[index].person != nil, !tokens[index].isPossessive, !page.stretches[tokens[index].stretch].isQuoted, opensClause(index), !isOneOfSeveral(index),
              let owner = named(index) else { return }
        let sentence = page.stretch(of: index)
        if index + 1 < sentence.upperBound, tokens[index + 1].gap == ", ",
           let close = (index + 2...sentence.upperBound).first(where: { !joins($0) }), tokens[close].gap == ", ",
           // "Hanna, a child, and Oskar", "Hanna, a child, a dog": several, not one.
           !has("and", close), !has("article", close), !has("number", close), !has("possessive", close), tokens[close].name == nil {
            let words = index + 1...close - 1
            if has("article", words.lowerBound) {
                // "Hanna, a child in her arms, sat" and "Hanna, a nurse behind the chair, sat" are about two.
                if !words.contains(where: { hasAny(["possessive", "object"], $0) || has("place", $0) && !has("of", $0) || tokens[$0].person != nil }) { readKnownPredicate(words.lowerBound, of: owner, saying, [.work, .ties, .looks, .body], isBeside: true) }
            } else {
                readDescribing(words, of: owner, saying, isWhole: false)
            }
        }
        guard index > sentence.lowerBound, tokens[index].gap == ", ", (sentence.lowerBound + 1..<index).allSatisfy({ joins($0) }) else { return }
        let words = sentence.lowerBound...index - 1
        guard has("with", words.lowerBound) else { return readDescribing(words, of: owner, saying, isWhole: true) }
        for thing in words where has("bodyPart", thing) && (thing == words.upperBound || has("and", thing + 1)) {
            var start = thing
            while start - 1 > words.lowerBound, !has("and", start - 1), !has("possessive", start - 1), !has("article", start - 1) { start -= 1 }
            if start - 1 > words.lowerBound, let group = page.value("possessive", start - 1), !people.may(owner, be: group) { return }
            guard (start..<thing).contains(where: { has("describing", $0) || has("colour", $0) }),
                  !(start...thing).contains(where: { has("preposition", $0) || has("not", $0) || has("passing", $0) || tokens[$0].name != nil || isSomebodyElses($0) }) else { continue }
            take(start...thing, of: owner, .person, .looks, saying)
        }
    }

    /// "He stood there for a while; a short, broad man, built like a barrel." What ends a sentence in which nobody else is.
    private mutating func readAfter(_ index: Int, _ saying: Saying) {
        let sentence = page.stretch(of: index), first = sentence.lowerBound
        guard has("article", index), !has("definite", index), index > first + 1, tokens[index].gap.contains(where: { ",;:-–—".contains($0) }),
              !page.stretches[tokens[index].stretch].isQuoted, let owner = owner(first), kind(of: owner) == .person else { return }
        // Whoever stands, sits or waits does nothing to anybody who could be meant instead: "he saw him at once, a tall man".
        var verb = first + 1
        while verb < index, isAdverb(verb), !has("not", verb) { verb += 1 }
        guard has("posture", verb), !(verb..<index).contains(where: { at in
            hasAny(["someone", "being", "job", "kin", "possessive", "object", "subject", "and"], at) || tokens[at].person != nil || People.isStranger(page, at)
        }) else { return }
        var head = index + 1
        while head < sentence.upperBound, !has("being", head), isAdverb(head) || has("describing", head) || has("colour", head), joins(head + 1) || joinsList(head + 1) { head += 1 }
        guard has("being", head), head > index + 1 else { return }
        // "A tall woman", said of a he, is somebody else.
        if let group = page.value("someone", head), !group.isEmpty {
            guard page.value("subject", first).map({ $0 == group || $0 == "i" }) ?? people.may(owner, be: group) else { return }
        }
        var last = head
        if head < sentence.upperBound {
            // "A short man, built like a barrel" ends there. "A short man, tired and wet, came in" is about somebody else.
            guard tokens[head + 1].gap == ", ", has("built", head + 1) || ends(head + 1, "past"), (head + 2...sentence.upperBound).allSatisfy({ joins($0) }) else { return }
            if has("built", head + 1) { last = sentence.upperBound }
        }
        take(index...last, of: owner, .person, .looks, saying)
    }

    /// "With his crooked nose, Oskar": inside what comes before the comma.
    private func isInOpeningWith(_ index: Int) -> Bool {
        let first = page.stretch(of: index).lowerBound
        return has("with", first) && !page.stretches[tokens[first].stretch].isQuoted && (first..<index).allSatisfy { joins($0 + 1) }
    }

    /// "Tall and thin", "forty and unmarried". What passes, such as "pale and shaking", ends it.
    private mutating func readDescribing(_ words: ClosedRange<Int>, of owner: Owner, _ saying: Saying, isWhole: Bool) {
        guard !words.contains(where: { hasAny(["preposition", "not", "passing", "article", "possessive", "subject", "object", "be", "have", "colour"], $0) || ends($0, "going") || tokens[$0].name != nil })
        else { return }
        func fits(_ part: Range<Int>) -> Bool { !part.isEmpty && part.allSatisfy { isAdverb($0) || has("describing", $0) && page.value("describing", $0) != "thing" } && !isAdverb(part.upperBound - 1) }
        let parts = words.split { has("and", $0) }.map { $0.first!..<$0.last! + 1 }
        if parts.allSatisfy(fits) { return take(words, of: owner, .person, .looks, saying) }
        guard !isWhole else { return }
        for part in parts {
            if fits(part) { take(part.lowerBound...part.upperBound - 1, of: owner, .person, .looks, saying) }
            if part.count == 1, has("single", part.lowerBound) { take(part.lowerBound...part.lowerBound, of: owner, .person, .ties, saying) }
        }
    }

    /// "Hanna and Greta were sisters", "Hanna and Oskar were married."
    private mutating func readTogether(_ be: Int, _ saying: Saying, isEarlier: Bool) {
        let first = page.stretch(of: be).lowerBound
        var last = be - 1
        while last > first, joins(last + 1), isAdverb(last) && !has("not", last) || has("have", last) { last -= 1 }
        guard last - 2 >= first, joins(last + 1), joins(last), joins(last - 1), has("and", last - 1), tokens[last].person != nil, tokens[last - 2].person != nil,
              !tokens[last].isPossessive, !tokens[last - 2].isPossessive, opensClause(last - 2) else { return }
        var word = be + 1
        while joins(word), isAdverb(word), !has("not", word) { word += 1 }
        guard joins(word), has("kin", word) || has("married", word), !joins(word + 1) || has("boundary", word + 1) && !has("like", word + 1) else { return }
        // "Were sisters" is to each other. "Were mothers" is not, and "were nieces" is to somebody else.
        let isMutual = has("married", word) || ["sister", "brother", "twin", "cousin"].contains(page.value("kin", word) ?? "")
        let kin = isMutual ? kin(named(last - 2), of: named(last), word) : nil
        for one in [last - 2, last] { take(last - 2...word, of: named(one), .person, .ties, saying, isEarlier: isEarlier, kin: kin) }
    }

    /// "There was a piano in the chapel."
    private mutating func readThere(_ index: Int, _ saying: Saying) {
        guard has("there", index), let be = (index + 1...index + 2).first(where: { joins($0) && has("be", $0) }), joins(be + 1),
              has("article", be + 1) || has("number", be + 1), !isNegated(index..<be + 1) else { return }
        let last = end(from: be + 1), places = page.stretch(of: index).filter { tokens[$0].place != nil }
        guard places.count == 1, let place = places.first, place > be + 2, place <= last, !tokens[place].isPossessive,
              let into = (be + 2..<place).last(where: { has("in", $0) }), (into + 1..<place).allSatisfy({ has("article", $0) }),
              // People come and go, and smells and sounds are read elsewhere.
              !(be + 1..<into).contains(where: { People.isStranger(page, $0) || hasAny(["being", "job", "kin", "sense", "someone"], $0) || tokens[$0].name != nil })
        else { return }
        let words = be + 1...into - 1, known = page.value("partOfPlace", headWord(words)).map { FactKind(name: ExactString($0)) }
        take(words, of: named(place), .place, known, saying, asking: "had " + text(words), allowing: [.holds, .look], isEarlier: isBeen(be))
    }

    // MARK: What a place is like

    /// "It smelled of tar", "the stove ticked", "the light in the shop was brown".
    private mutating func readSense(_ index: Int, _ saying: Saying) {
        guard let value = page.value("sense", index), !tokens[index].isPossessive else { return }
        let sentence = page.stretch(of: index)
        // The part of the sentence it stands in.
        var first = index, last = index
        while first > sentence.lowerBound, joins(first), !has("boundary", first - 1) { first -= 1 }
        while joins(last + 1), !has("boundary", last + 1) || has("like", last + 1) { last += 1 }
        guard !isNegated(first..<last + 1), !has("have", index - 1) || !has("subject", index - 2) else { return }
        // "Of tar and wet rope", unless something new begins after the "and".
        if value == "smell", joins(last + 1), has("and", last + 1), joins(last + 2) {
            let more = end(from: last + 2)
            let isNew = (last + 2...more).contains { at in tokens[at].name != nil || hasAny(["be", "have", "state", "subject", "sense"], at) }
            if !isNew { last = more }
        }
        // A person who does something with a lamp says nothing about the room, unless a clause of its own begins.
        let subjects = (sentence.lowerBound...index).filter { (tokens[$0].person != nil || page.value("subject", $0).map { $0 != "it" } ?? false) && opensClause($0) }
        let says = (first...last).contains { has("be", $0) || has("smellVerb", $0) || ends($0, "past") }
        let isOwnClause = first == sentence.lowerBound || !joins(first) || has("newClause", first - 1) && says
        guard !subjects.contains(where: { $0 >= first }), subjects.isEmpty || isOwnClause else { return }

        let verb = has("smellVerb", index) || ends(index, "past")
        let start = verb && has("subject", first) ? index : first
        let kind = FactKind(name: ExactString(value))
        var subject = first
        while subject < index, has("article", subject) { subject += 1 }
        if isExcepted(subject) || (first..<index).contains(where: isSomebodyElses) { return }
        if subject < index, tokens[subject].place != nil, !tokens[subject].isPossessive {
            return take(index...last, of: named(subject), .place, kind, saying)
        }
        if page.value("subject", first) == "it", let place = placeBefore(first) { return take(start...last, of: place, .place, kind, saying) }
        if verb, let owner = self.subject(of: index), self.kind(of: owner) == .place { return take(index...last, of: owner, .place, kind, saying) }
        // "In the kitchen a clock ticked", "the light in the shop"
        let here = sentence.filter { tokens[$0].place != nil }
        if here.count == 1, here[0] > 0, (max(0, here[0] - 3)..<here[0]).contains(where: { has("in", $0) }) {
            return take(first...last, of: named(here[0]), .place, kind, saying)
        }
        // Nothing here says which place. It may be the one spoken of.
        guard says else { return }
        var places: [Who] = []
        for page in pages[...number].reversed() where places.isEmpty && page.section == self.page.section && page.scene == self.page.scene {
            for (at, token) in page.tokens.enumerated().reversed() where page.block != self.page.block || at < index {
                if let place = token.place, !places.contains(.item(place.item)) { places.append(.item(place.item)) }
            }
        }
        take(start...last, of: .open(places), .place, kind, saying)
    }
}
