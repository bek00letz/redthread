import Foundation
import NaturalLanguage
import ProjectModel
import StoryMemory

/// Finds every place a name is written, and decides which of them are surely it.
///
/// Two rules come before the others. Only what the author settled is sure, and only if nothing beside it could make
/// it another name. And nothing is passed over: wherever the memory has this person by a name, the place is sure, or put to
/// the author, or has a name the author keeps. Once the plan is applied, each of them has the new name or is in the plan with
/// the old one, and nothing else in the book has changed.
public struct Renamer: Sendable {
    private let languages: [String: RenameLanguage]
    private let tagger: @Sendable () -> any WordTagger

    public init(
        languages: [RenameLanguage] = [.english] + RenameLanguage.withEndings, tagger: @escaping @Sendable () -> any WordTagger = { MacTagger() }
    ) {
        self.tagger = tagger
        self.languages = Dictionary(languages.map { ($0.code, $0) }, uniquingKeysWith: { _, last in last })
    }

    /// - Parameters:
    ///   - record: the memory's latest reading. Without one nobody is known, and little is sure.
    ///   - settled: forms of which everyone written this way is this one, as the author just said, or as they are asked. What is
    ///     sure for nothing but this has the reason `.everyone`, so it can be held back until they answered.
    public func plan(_ name: NewName, in project: Project, record: StoryRecord, settled: Set<String> = []) -> RenamePlan {
        var search = Search(name, project, record, languages, tagger(), settled: settled)
        search.lookAround()
        var plan = RenamePlan(name: name, project: project)
        for text in project.texts {
            let entries = search.entries(in: text)
            for (group, entry) in entries + search.passedOver(in: text, by: entries) {
                switch group {
                case .sure where entry.place.isNote: plan.ownNotes.append(entry)
                case .sure: plan.sure.append(entry)
                case .look: plan.look.append(entry)
                case .leftAlone: plan.leftAlone.append(entry)
                }
            }
        }
        plan.nearby = search.nearby(plan.sure + plan.ownNotes + plan.look)
        return plan
    }
}

/// One form of the name, ready to be looked for.
struct Pattern {
    var form: NameForm
    var words: [Word]
    /// Which words of the form stand in each piece between spaces, and what the piece becomes. Nil if the new name
    /// has another number of pieces, so only the whole can be replaced.
    var pieces: [(words: Range<Int>, new: String?)]?

    init?(_ form: NameForm) {
        self.form = form
        words = Words.read(form.old)
        guard !words.isEmpty else { return nil }
        let new = form.new?.split(separator: " ").map(String.init)
        var starts = words.indices.filter { $0 == 0 || words[$0].gap.contains(where: \.isWhitespace) }
        starts.append(words.count)
        let old = form.old.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let new, new.count == starts.count - 1, old.count == new.count else { return }
        pieces = new.indices.map { (starts[$0]..<starts[$0 + 1], old[$0] == new[$0] ? nil : new[$0]) }
    }
}

struct Search {
    enum Group { case sure, look, leftAlone }

    /// Someone's name at a place in the text, as the memory has it.
    private struct Known {
        var range: Range<Int>
        var item: ItemID
        var judgement: Judgement
    }

    let name: NewName
    let project: Project
    let record: StoryRecord
    let languages: [String: RenameLanguage]
    let world: WorldID
    let patterns: [Pattern]
    private let known: [BlockID: [Known]]
    private let pointedOut: Set<Passage>
    /// Passages and spellings the author said mean someone else.
    private let pointedElsewhere: Set<Passage>, isSomeoneElses: [String: Set<String>]
    /// Forms the author wasn't asked about.
    private let unasked: Set<String>
    private let cards: Set<ItemID>
    /// Unknown also for a thing: then no word is doubted for sounding like a place, or like somebody.
    private let kind: FoundKind
    /// Forms of which the author said that everyone written this way is one person or place.
    private let onlyOne: Set<String>
    /// Those of them the memory hasn't heard of yet.
    private let settled: Set<String>
    private let notNames: Set<String>
    private let blocks: [BlockID: TextBlock]
    private let ownCards: Set<ItemID>
    let verses: Set<BlockID>, quotes: Set<BlockID>
    private let tagger: any WordTagger
    private var wordData: [String: Bool] = [:]
    private var dates: [LanguageTag: Set<String>] = [:]
    private var wellKnownPlaces: [String: Bool] = [:]
    /// What the whole book shows of each form.
    private var shown: [String: Shown] = [:]

    init(_ name: NewName, _ project: Project, _ record: StoryRecord, _ languages: [String: RenameLanguage], _ tagger: any WordTagger, settled: Set<String>) {
        self.settled = settled
        self.tagger = tagger
        self.name = name
        self.project = project
        self.record = record
        self.languages = languages
        let entity = record.entity(name.item), item = project.item(name.item)
        world = entity?.world ?? item?.world ?? project.worlds[0].id
        kind = entity?.kind ?? (item?.foundAs == .place ? .known(.place) : item?.foundAs == .person ? .known(.person) : .unknown)
        cards = Set(project.items.flatMap { [$0.id] + $0.absorbed.map(\.id) })
        // Names the author was not shown are found too, and put to them.
        let others = (entity?.names.map(\.text) ?? []) + (item.map { [$0.name.string] + $0.otherNames.map(\.text.string) } ?? [])
        var forms = name.forms
        var unasked: Set<String> = []
        for other in others where !forms.contains(where: { $0.old == other }) {
            let parts = NameParts(other, record.nameWords)
            // "Aunt Marta" follows from "Marta".
            if parts.before.count + parts.after.count > 0, let known = name.forms.first(where: { $0.old == parts.text }) {
                forms.append(NameForm(.titled, other, to: known.new.map { (parts.before + [$0] + parts.after).joined(separator: " ") }))
                if known.new == nil { continue }
            } else {
                forms.append(NameForm(.other, other, to: nil))
            }
            unasked.insert(other)
        }
        self.unasked = unasked
        patterns = forms.compactMap(Pattern.init).sorted { $0.words.count > $1.words.count }
        var known: [BlockID: [Known]] = [:]
        for entity in record.entities {
            for mention in entity.mentions {
                known[mention.passage.block, default: []].append(Known(range: mention.passage.range, item: entity.id, judgement: mention.judgement))
            }
        }
        self.known = known
        var pointedElsewhere: Set<Passage> = [], isSomeoneElses: [String: Set<String>] = [:]
        var pointedOut: Set<Passage> = [], onlyOne: Set<String> = [], notNames: Set<String> = []
        for answer in project.authorAnswers {
            switch answer {
            case .mention(let passage, let id) where project.item(id)?.id ?? id == name.item: pointedOut.insert(passage)
            case .mention(let passage, _): pointedElsewhere.insert(passage)
            case .same(let one, let two, world, _):
                isSomeoneElses[one, default: []].insert(two)
                isSomeoneElses[two, default: []].insert(one)
            case .onlyOne(let text, world): onlyOne.insert(text)
            case .notAName(let text, world): notNames.insert(text)
            default: break
            }
        }
        (self.pointedElsewhere, self.isSomeoneElses) = (pointedElsewhere, isSomeoneElses)
        (self.pointedOut, self.onlyOne, self.notNames) = (pointedOut, onlyOne, notNames)
        ownCards = item.map { Set([$0.id] + $0.absorbed.map(\.id)) } ?? [name.item]
        var blocks: [BlockID: TextBlock] = [:]
        func add(_ block: TextBlock) {
            blocks[block.id] = block
            for inline in block.inlines {
                switch inline {
                case .footnote(let footnote): footnote.content.forEach(add)
                case .picture(let picture): picture.caption.forEach(add)
                case .text, .unknown: break
                }
            }
        }
        project.sections.values.flatMap(\.blocks).forEach(add)
        self.blocks = blocks
        verses = Set(blocks.values.filter { $0.kind == .verse }.map(\.id))
        quotes = Set(blocks.values.filter { [.quote, .epigraph].contains($0.kind) }.map(\.id))
    }

    // MARK: Finding

    /// Where a form is written: its words, and how they differ from the form.
    struct Hit {
        enum Case { case same, shouted, lower, mixed }

        var pattern: Pattern
        var words: Range<Int>
        var letters: Case
        var isAcrossALine = false
        var isJoinedOtherwise = false
    }

    mutating func entries(in text: PlacedText) -> [(Group, RenamePlan.Entry)] {
        let plain = text.text.string, words = Words.read(plain)
        guard !words.isEmpty else { return [] }
        let code = RenameLanguage.code(text.language.name.string), language = languages[code]
        var result: [(Group, RenamePlan.Entry)] = [], at = 0
        while at < words.count {
            if let hit = self.hit(patterns, words, at) {
                result.append(judge(hit, text, words, language))
                at = hit.words.upperBound
            } else {
                if let entry = nearly(words[at], text, language) { result.append(entry) }
                at += 1
            }
        }
        return result
    }

    func hit(_ patterns: [Pattern], _ words: [Word], _ at: Int) -> Hit? {
        var best: Hit?
        for pattern in patterns where at + pattern.words.count <= words.count {
            if let best, best.pattern.words.count > pattern.words.count { break }
            var hit = Hit(pattern: pattern, words: at..<at + pattern.words.count, letters: .same), cases: Set<Hit.Case> = []
            let fits = pattern.words.indices.allSatisfy { index in
                let word = words[at + index], expected = pattern.words[index]
                if word.key != expected.key {
                    if word.key.count > 1, word.key == expected.key.uppercased() { cases.insert(.shouted) }
                    else if word.key == expected.key.lowercased() { cases.insert(.lower) }
                    else if word.key.lowercased() == expected.key.lowercased() { cases.insert(.mixed) }
                    else { return false }
                } else if word.key != word.key.uppercased() { cases.insert(.same) }
                guard index > 0 else { return true }
                guard words[at + index - 1].end == words[at + index - 1].range.upperBound else { return false }
                // "Dr." and "Dr"
                let isAfterTitle = record.nameWords.titles.contains(words[at + index - 1].key.lowercased())
                let gap = word.gap, isLine = gap.contains { $0.isNewline || $0 == "\u{2028}" }
                if isLine { hit.isAcrossALine = true } else if gap != expected.gap, !isAfterTitle || gap.filter({ $0 != "." }) != expected.gap.filter({ $0 != "." }) { hit.isJoinedOtherwise = true }
                return !gap.isEmpty && gap.allSatisfy { $0.isWhitespace || "-.\u{2010}\u{2011}".contains($0) }
                    && (gap.contains(".") ? isAfterTitle || expected.gap.contains(".") : true)
            }
            guard fits else { continue }
            hit.letters = cases.count > 1 ? .mixed : cases.first ?? .same
            // "MARTA" is itself before it is "Marta" in capitals.
            if hit.letters == .same { return hit }
            best = best ?? hit
        }
        return best
    }

    /// A word that holds the name without being it: "Vances", "MartaVance", "Rosemary", "Martei".
    private func nearly(_ word: Word, _ text: PlacedText, _ language: RenameLanguage?) -> (Group, RenamePlan.Entry)? {
        guard word.isCapitalised, text.world ?? world == world else { return nil }
        func entry(_ group: Group, _ new: String?, _ reason: RenamePlan.Reason) -> (Group, RenamePlan.Entry) {
            (group, self.entry(text, word.range, new, [], [reason]))
        }
        for pattern in patterns where pattern.words.count == 1 && pattern.words[0].key.count > 2 {
            let old = pattern.words[0].key, new = pattern.form.new
            if let language, !language.plural.usual.isEmpty, word.key == language.family(old) {
                return entry(new == nil ? .leftAlone : .look, new.map(language.family), new == nil ? .kept : .family)
            }
            if language?.namesTakeEndings ?? true {
                let stem = old.count > 3 && old.last.map { "aăeiouyаяеиоуыйь".contains($0) } ?? false ? String(old.dropLast()) : old
                if word.key != old, word.key.hasPrefix(stem), word.key.count - stem.count <= 4 { return entry(new == nil ? .leftAlone : .look, nil, .mayHaveAnEnding) }
            }
            if word.key.hasPrefix(old), let next = word.key.dropFirst(old.count).first {
                guard next.isUppercase || next.isNumber else { return entry(.leftAlone, nil, .insideAnotherWord) }
                return entry(new == nil ? .leftAlone : .look, new.map { $0 + word.key.dropFirst(old.count) }, .joined)
            }
            if word.key.hasSuffix(old) { return entry(new == nil ? .leftAlone : .look, new.map { word.key.dropLast(old.count) + $0 }, .joined) }
        }
        return nil
    }

    private func entry(
        _ text: PlacedText, _ range: Range<Int>, _ new: String?, _ parts: [Project.NameChange.Part], _ reasons: [RenamePlan.Reason]
    ) -> RenamePlan.Entry {
        .init(place: text.place, section: text.section, range: range, old: text.text.string.words(at: range), new: new, reasons: reasons,
              parts: parts.isEmpty ? [.init(range, ExactString(new ?? ""))] : parts, suggested: new)
    }

    // MARK: New words

    /// What the words become, and only the parts of them that change.
    private func change(_ hit: Hit, _ text: PlacedText, _ words: [Word], _ range: Range<Int>) -> (new: String, parts: [Project.NameChange.Part])? {
        guard var new = hit.pattern.form.new else { return nil }
        func cased(_ text: String) -> String { hit.letters == .shouted ? text.uppercased() : hit.letters == .lower ? text.lowercased() : text }
        let own = words[hit.words].map { $0 }, plain = text.text.string
        let ending = plain.words(at: own.last!.range.upperBound..<range.upperBound)
        /// "James'" becomes "Vera's", with the same kind of mark.
        let newEnding = ending.count == 1 ? ending + "s" : ending
        if let pieces = hit.pattern.pieces, !hit.isJoinedOtherwise {
            var parts: [Project.NameChange.Part] = [], full = plain.words(at: range)
            for piece in pieces {
                guard let new = piece.new else { continue }
                let low = own[piece.words.lowerBound].range.lowerBound, isLast = piece.words.upperBound == own.count
                // A full stop belongs to the piece, as in "Mrs.".
                let stops = !isLast && own[piece.words.upperBound].gap.hasPrefix(".")
                let high = own[piece.words.upperBound - 1].range.upperBound + (stops ? 1 : 0)
                let changesEnding = isLast && newEnding != ending
                parts.append(.init(low..<(changesEnding ? range.upperBound : high), ExactString(cased(new) + (changesEnding ? newEnding : ""))))
            }
            for part in parts.reversed() {
                let units = full.utf16, from = part.range.lowerBound - range.lowerBound, to = part.range.upperBound - range.lowerBound
                let low = units.index(units.startIndex, offsetBy: from), high = units.index(units.startIndex, offsetBy: to)
                full.replaceSubrange(low..<high, with: part.new.string)
            }
            return parts.isEmpty ? nil : (full, parts)
        }
        // A line break goes where the first space is.
        if hit.isAcrossALine, let space = new.firstIndex(of: " ") { new.replaceSubrange(space...space, with: "\u{2028}") }
        return (cased(new) + newEnding, [.init(range, ExactString(cased(new) + newEnding))])
    }

    // MARK: Judging

    private mutating func judge(_ hit: Hit, _ text: PlacedText, _ words: [Word], _ language: RenameLanguage?) -> (Group, RenamePlan.Entry) {
        let first = words[hit.words.lowerBound], last = words[hit.words.upperBound - 1], plain = text.text.string
        var doubts: [RenamePlan.Reason] = []
        var range = first.range.lowerBound..<last.range.upperBound
        let named = range
        if last.end > last.range.upperBound {
            range = range.lowerBound..<last.end
        } else if let ending = bareEnding(last, plain, words, hit.words.upperBound) {
            range = range.lowerBound..<range.upperBound + 1
            if ending { doubts.append(.mayBeAPossessive) }
        }
        let new = change(hit, text, words, range)
        func result(_ group: Group, _ reasons: [RenamePlan.Reason]) -> (Group, RenamePlan.Entry) {
            (group, entry(text, range, new?.new, new?.parts ?? [], reasons))
        }

        // What is surely not it, or not to be touched.
        if let other = text.world, other != world { return result(.leftAlone, [.anotherWorld]) }
        let role = text.section.flatMap { project.sections[$0]?.header.role }, isOnTitlePage = role == .titlePage || [.projectTitle, .projectAuthor].contains(text.place)
        if let role, !isOnTitlePage, Pieces.outsideTheStory.contains(role) { return result(.leftAlone, [.outsideTheStory]) }
        if isOnTitlePage, let author = authorsName(named, plain) {
            // Whoever wrote the book is no "Marta" of the story because they are called Marta too.
            guard author == named || isWhole(hit.pattern.form) else { return result(.leftAlone, [.partOfAnotherName(nil)]) }
            doubts.append(.authorsName)
        }
        let isUnasked = unasked.contains(hit.pattern.form.old)
        if new == nil { return isUnasked ? result(.look, [.notAsked]) : result(.leftAlone, [.kept]) }
        if isUnasked { doubts.append(.afterTitle) }
        if quotes.contains(where: { text.place == .block($0) }) { doubts.append(.quoted) }
        // "marta" above a line is MARTA on the page.
        if hit.letters == .lower, hit.pattern.form.old != hit.pattern.form.old.lowercased(), !isShownInCapitals(text) { return result(.leftAlone, [.withoutCapital]) }
        let before = hit.words.lowerBound > 0 ? words[hit.words.lowerBound - 1] : nil
        let after = hit.words.upperBound < words.count ? words[hit.words.upperBound] : nil
        if hit.words.count == 1, isDate(first, before, after, text.language) { return result(.leftAlone, [.date]) }

        // Only the author, or the words themselves, can say that it is someone else. What the memory thinks is a doubt.
        var own: Judgement?, isPointedOut = false, isKnown = false, others: Set<ItemID> = []
        if case .block(let block) = text.place {
            isPointedOut = pointedOut.contains { $0.block == block && $0.range == named && $0.quote.string == plain.words(at: named) }
            func isPointedElsewhere(_ range: Range<Int>) -> Bool {
                pointedElsewhere.contains { $0.block == block && $0.range == range && $0.quote.string == plain.words(at: range) }
            }
            for other in known[block] ?? [] where other.range.overlaps(named) && other.range.upperBound <= plain.utf16.count {
                let isSame = other.item == name.item || ownCards.contains(other.item) || other.range == named && isNobodyElse(other.item, hit.pattern.form)
                if isSame { own = other.judgement; continue }
                guard other.range.lowerBound <= named.lowerBound, other.range.upperBound >= named.upperBound else { continue }
                isKnown = true
                if isPointedElsewhere(other.range) || other.range == named && isSettledAsSomeoneElse(hit.pattern.form, other.item) {
                    return result(.leftAlone, [other.range == named ? .someoneElse(other.item) : .partOfAnotherName(other.item)])
                }
                let rest = words.filter { other.range.overlaps($0.range) && !named.overlaps($0.range) }.map { $0.key.lowercased() }
                // "Miss Hale" may be another Hale, or this one with a title.
                // "Old Hale" too, as long as the author has no card for that one.
                let isCard = cards.contains(other.item)
                if rest.allSatisfy({ record.nameWords.titles.contains($0) || !isCard && record.nameWords.describes($0) }) { others.insert(other.item); continue }
                let isAThing = record.entity(other.item)?.kind == .known(.place) && kind == .known(.person) && rest.contains { language?.things.contains($0) ?? false }
                if isCard || isAThing { return result(.leftAlone, [.partOfAnotherName(other.item)]) }
                doubts.append(.partOfAnotherName(other.item))
            }
        }
        if let before, before.key.count == 1, before.isCapitalised, first.gap.first == ".", hit.pattern.form.role == .last {
            let initials = Set(patterns.flatMap(\.words).compactMap(\.key.first).map(String.init))
            guard initials.contains(before.key) else { return result(.leftAlone, [.partOfAnotherName(nil)]) }
            doubts.append(.afterInitial)
        }

        doubts += self.doubts(hit, named, text, words, language)
        others.formUnion(sharing(hit.pattern.form))
        if !others.isEmpty { doubts.append(.sharedWith(record.entities.map(\.id).filter(others.contains))) }
        let form = hit.pattern.form.old
        // A first name and a surname together are one person, unless something says otherwise.
        let isWhole = kind == .known(.person) && isWhole(hit.pattern.form) && hit.letters == .same && !notNames.contains(form)
        // Text nobody reads, such as a hole or the title page: nothing is known for or against it, so the author's word and the words themselves decide.
        func unread() -> (Group, RenamePlan.Entry) {
            let isAuthors = isWhole || onlyOne.contains(form), isSettled = isAuthors || settled.contains(form)
            return isSettled && !notNames.contains(form) && doubts.isEmpty ? result(.sure, [isAuthors ? .author : .everyone]) : result(.look, [.notRead] + doubts)
        }
        switch text.place {
        case .block(let id):
            if isPointedOut, doubts.allSatisfy(isAboutWhom) { return result(.sure, [.author]) }
            if own == nil, !isKnown, isOnTitlePage || blocks[id]?.holes.contains(where: { $0.contains(named.lowerBound) }) ?? false { return unread() }
            guard let own else { return result(.look, (isKnown ? [] : [.notInMemory]) + doubts) }
            let isAuthors = (own.certainty == .certain || isWhole) && !hasLoose(hit.pattern.form), isSettled = isAuthors || settled.contains(form)
            if isSettled, doubts.isEmpty { return result(.sure, [isAuthors ? .author : .everyone]) }
            return result(.look, (isSettled ? [] : [.memory(own)]) + doubts)
        case .itemName(let id), .itemOtherName(let id, _):
            let isWhole = range == 0..<plain.utf16.count
            return ownCards.contains(id) && isWhole ? result(.sure, [.itsOwnName]) : result(.look, [.notRead] + doubts)
        case .decisionName:
            let isWhole = range == 0..<plain.utf16.count
            return isWhole && !notNames.contains(plain) && sharing(hit.pattern.form).isEmpty ? result(.sure, [.itsOwnName]) : result(.look, [.notRead] + doubts)
        // Nobody reads the notes, so nothing is known against them. What the words themselves leave open is still asked.
        case _ where text.place.isNote: return doubts.isEmpty ? result(.sure, [.notRead]) : result(.look, [.notRead] + doubts)
        default: return unread()
        }
    }

    /// A first name and a surname, with nothing around them.
    private func isWhole(_ form: NameForm) -> Bool {
        let parts = NameParts(form.old, record.nameWords)
        return [.full, .short].contains(form.role) && parts.name.count > 1 && parts.before.count + parts.after.count == 0
    }

    private func isShownInCapitals(_ text: PlacedText) -> Bool {
        guard case .block(let id) = text.place, let block = blocks[id] else { return false }
        return ProjectForm.named(project.form).shown(block.kind) == .inCapitals
    }

    /// Wherever the memory has them by a name and no entry is about it, or only one that leaves it alone without the author
    /// having said so. Each of these is put to the author.
    func passedOver(in text: PlacedText, by entries: [(Group, RenamePlan.Entry)]) -> [(Group, RenamePlan.Entry)] {
        guard case .block(let block) = text.place else { return [] }
        let plain = text.text.string
        return (known[block] ?? []).compactMap { one in
            guard one.item == name.item || ownCards.contains(one.item), one.range.upperBound <= plain.utf16.count else { return nil }
            let here = entries.filter { $0.1.range.overlaps(one.range) }
            guard here.allSatisfy({ $0.0 == .leftAlone && !isAuthors($0.1) }) else { return nil }
            let words = Words.read(plain.words(at: one.range))
            // "The captain" and "her father" are no names.
            guard !words.allSatisfy(\.isLowercase) else { return nil }
            return (.look, here.first.map { entry in
                var entry = entry.1
                entry.reasons = entry.reasons.filter { $0 != .withoutCapital } + [.memory(one.judgement)]
                return entry
            } ?? entry(text, one.range, nil, [], [.notAsked]))
        }
    }

    /// Whether the author decided that it stays.
    private func isAuthors(_ entry: RenamePlan.Entry) -> Bool {
        entry.reasons.contains { if case .kept = $0 { true } else if case .someoneElse = $0 { true } else if case .partOfAnotherName(.some) = $0 { true } else { false } }
    }

    /// The name of the author that these words are in, if they are.
    private func authorsName(_ words: Range<Int>, _ text: String) -> Range<Int>? {
        let author = project.author.string.trimmingCharacters(in: .whitespacesAndNewlines), text = text as NSString
        var from = 0
        while !author.isEmpty {
            let found = text.range(of: author, options: .caseInsensitive, range: NSRange(location: from, length: text.length - from))
            guard let there = Range(found) else { return nil }
            if there.lowerBound <= words.lowerBound, there.upperBound >= words.upperBound { return there }
            from = there.upperBound
        }
        return nil
    }

    /// Doubts about who is meant, which end when the author points at the words.
    private func isAboutWhom(_ reason: RenamePlan.Reason) -> Bool {
        switch reason {
        case .sharedWith, .partOfAnotherName, .mayBeAnother, .mayBeAPlace, .mayBeAPerson, .mayBeASaying, .afterArticle, .afterTitle, .afterInitial, .mayBeAThing, .beforeANoun, .besideAName, .inItalics, .inQuotes, .quoted, .noWordData, .memory: true
        default: false
        }
    }

    /// Whether the author said that this spelling is another name of someone else.
    private func isSettledAsSomeoneElse(_ form: NameForm, _ other: ItemID) -> Bool {
        let same = isSomeoneElses[form.old] ?? [], mine = Set(patterns.map(\.form.old))
        guard same.isDisjoint(with: mine) else { return false }
        return record.entity(other)?.names.contains { same.contains($0.text) } ?? false
    }

    /// The memory keeps a name apart as long as it doesn't know whose it is. Once the author said that everyone with it is one
    /// person, that is nobody else, unless they made a card for them.
    private func isNobodyElse(_ other: ItemID, _ form: NameForm) -> Bool {
        settled.contains(form.old) && !cards.contains(other) && record.entity(other)?.names.allSatisfy { other in
            other.text == form.old || NameParts(other.text, record.nameWords).text == form.old
        } ?? false
    }

    /// Whether there are such others, so that only the author's word about everyone makes a place sure.
    private func hasLoose(_ form: NameForm) -> Bool {
        settled.contains(form.old) && record.entities.contains { $0.world == world && $0.id != name.item && $0.names.contains { $0.text == form.old } && isNobodyElse($0.id, form) }
    }

    /// Others who have this name. Unless the author said that it is one person's, also as part of a longer one.
    private func sharing(_ form: NameForm) -> [ItemID] {
        let words = Words.read(form.old).map(\.key), isSettled = onlyOne.contains(form.old) || settled.contains(form.old)
        return record.entities.filter { entity in
            entity.world == world && entity.id != name.item && !ownCards.contains(entity.id) && !isNobodyElse(entity.id, form) && entity.names.contains { other in
                let theirs = Words.read(other.text).map(\.key)
                // "Vale" may be Corrin Vale also while nobody knows what Corrin Vale is.
                let mayBePerson = switch entity.kind { case .known(.person), .unknown: true; case .known(.place): false }
                return theirs == words || !isSettled && mayBePerson && words.count == 1 && theirs.contains(words[0])
            }
        }.map(\.id)
    }

    /// Whether an apostrophe after an "s" ends the name, as in "James' hat". The value says if it may as well close
    /// a quotation.
    private func bareEnding(_ last: Word, _ plain: String, _ words: [Word], _ next: Int) -> Bool? {
        guard let end = last.key.last, "sxzSXZ".contains(end), let mark = plain.words(at: last.range.upperBound..<last.range.upperBound + 1).first,
              mark == "'" || mark == "’", next < words.count, words[next].gap.dropFirst().allSatisfy(\.isWhitespace), words[next].gap.count > 1,
              words[next].isLowercase else { return nil }
        let start = plain.words(at: 0..<last.range.lowerBound)
        return start.contains("‘") || start.first == "'" || start.contains(" '")
    }

    private mutating func isDate(_ word: Word, _ before: Word?, _ after: Word?, _ language: LanguageTag) -> Bool {
        if dates[language] == nil { dates[language] = LanguageRules.dateWords(language.name.string) }
        guard dates[language]!.contains(word.key.lowercased()) else { return false }
        func isNumber(_ word: Word?) -> Bool { word?.key.first?.isNumber ?? false }
        return isNumber(before) && word.gap.allSatisfy { $0.isWhitespace } || isNumber(after) && after!.gap.allSatisfy { $0.isWhitespace || $0 == "," }
    }

    /// What stands beside the words that could make them another name, or no name.
    private mutating func doubts(_ hit: Hit, _ range: Range<Int>, _ text: PlacedText, _ words: [Word], _ language: RenameLanguage?) -> [RenamePlan.Reason] {
        let plain = text.text.string, first = words[hit.words.lowerBound], last = words[hit.words.upperBound - 1]
        var result: [RenamePlan.Reason] = []
        if language == nil || language!.namesTakeEndings { result.append(.language(text.language)) }
        if let language, !language.namesTakeEndings, !hasWordData(language) { result.append(.noWordData(text.language)) }
        if hit.isAcrossALine { result.append(.acrossALine) }
        if hit.isJoinedOtherwise || hit.letters == .mixed { result.append(.writtenDifferently) }
        let before = hit.words.lowerBound > 0 ? words[hit.words.lowerBound - 1] : nil
        let after = hit.words.upperBound < words.count ? words[hit.words.upperBound] : nil

        // Right beside it, without a space.
        let left = plain.words(at: max(0, range.lowerBound - 1)..<range.lowerBound), end = max(last.end, range.upperBound)
        let right = plain.words(at: end..<min(plain.utf16.count, end + 1)), hyphens = ["-", "\u{2010}", "\u{2011}"]
        if hyphens.contains(left) && first.gap.count == 1 || hyphens.contains(right) && after?.gap.count == 1 { result.append(.hyphenated) }
        if ["_", "@", "/", "\\", "#"].contains(left) || ["_", "@", "/", "\\"].contains(right)
            || [left == "." && first.gap.count == 1, right == "." && after?.gap.count == 1].contains(true) { result.append(.joined) }
        if ["“", "‘", "\"", "'", "«", "„"].contains(left), ["”", "’", "\"", "'", "»", "“"].contains(right) { result.append(.inQuotes) }

        let isSpeaker = language.map { speaks(hit.words, words, $0) } ?? false, seen = shown[hit.pattern.form.old] ?? Shown()

        // The words before and after.
        if let before, !first.gap.isEmpty, first.gap.allSatisfy(\.isWhitespace) || first.gap.first == "." && record.nameWords.titles.contains(before.key.lowercased()) {
            let key = before.key.lowercased(), startsSentence = isFirst(hit.words.lowerBound - 1, words)
            if LanguageRules.articles.contains(key) {
                result.append(.afterArticle)
            } else if language?.things.contains(key) ?? false {
                result.append(.mayBeAThing)
            } else if kind == .known(.person), hit.words.count == 1, last.end == last.range.upperBound, let language, isBeforeAPlace(hit.words.lowerBound - 1, words, language),
                      !seen.isSomebody || language.onlyBeforePlaces.contains(key) || language.of.contains(key) {
                result.append(.mayBeAPlace)
            } else if language?.tellsApart.contains(key) ?? false {
                result.append(.mayBeAnother)
            } else if record.nameWords.titles.contains(key) {
                result.append(.afterTitle)
            } else if before.isCapitalised, before.key != "I", !record.nameWords.fond.contains(key), !startsSentence || !(language?.openers.contains(key) ?? false) {
                result.append(.besideAName)
            }
        }
        if let language, !language.namesTakeEndings, !result.contains(.afterArticle), closesANounPhrase(hit.words, words, plain, language) {
            result.append(.afterArticle)
        }
        if let after, !after.gap.isEmpty, after.gap.allSatisfy(\.isWhitespace) {
            if after.isCapitalised, after.key != "I" {
                result.append(.besideAName)
            } else if last.end == last.range.upperBound, after.isLowercase, !isSpeaker, mayBeANoun(after, plain, text.language) {
                result.append(.beforeANoun)
            }
        }
        if let language { result += explained(hit.words, words, plain, language) }
        if hit.words.count == 1, let language, !language.plainEndings.isEmpty, !result.contains(.mayBeAPlace) {
            let tag = tagged(first, plain, .nameType, language.code)
            switch kind {
            case .known(.place): if tag == .personalName { result.append(.mayBeAPerson) }
            case .known(.person):
                // Beside a place, as in "Marta, Texas", it is one whatever else it is. Otherwise a name that is somebody all through
                // the book needs more against it than that there is such a place, or that the Mac once took it for one.
                let isBesideOne = after.map { $0.gap == ", " && $0.isCapitalised && isWellKnownPlace($0.key, language) } ?? false
                let isPlace = tag == .placeName && !seen.isUsuallyAPerson || isWellKnownPlace(first.key, language)
                if isBesideOne || isPlace && !isSpeaker && !seen.isSomebody { result.append(.mayBeAPlace) }
            case .unknown: break
            }
        }
        if case .block(let id) = text.place, let block = blocks[id] { result += marks(block, range, plain) }
        return result
    }

    // MARK: What the whole book shows

    /// How a form is used all through the book. The words beside one place can mislead, the whole book hardly can.
    private struct Shown {
        /// Places where only somebody can be meant.
        var person = 0
        /// Places where only a place or a thing can be.
        var other = 0
        /// How often the Mac took it for a person and for a place.
        var taggedPerson = 0, taggedPlace = 0

        /// Somebody again and again, and never anywhere or anything. If there is a town or a ship by that name too, each place
        /// is put to the author as if the book said nothing.
        var isSomebody: Bool { person >= 5 && other == 0 }
        var isUsuallyAPerson: Bool { other == 0 && taggedPerson >= 10 && taggedPerson >= 9 * taggedPlace }
    }

    mutating func lookAround() {
        guard kind == .known(.person) else { return }
        for text in project.texts where text.world ?? world == world {
            guard case .block = text.place, let language = languages[RenameLanguage.code(text.language.name.string)], !language.namesTakeEndings, hasWordData(language) else { continue }
            let plain = text.text.string, words = Words.read(plain)
            var at = 0
            while at < words.count {
                guard let hit = self.hit(patterns, words, at) else { at += 1; continue }
                at = hit.words.upperBound
                guard hit.words.count == 1, hit.letters == .same else { continue }
                let index = hit.words.lowerBound, tag = tagged(words[index], plain, .nameType, language.code)
                var one = shown[hit.pattern.form.old] ?? Shown()
                if tag == .personalName { one.taggedPerson += 1 } else if tag == .placeName { one.taggedPlace += 1 }
                if speaks(hit.words, words, language) { one.person += 1 } else if isElsewhere(index, words, tag, language) { one.other += 1 }
                shown[hit.pattern.form.old] = one
            }
        }
    }

    /// "“No,” cried Marta", "Marta nodded", "Marta herself": nothing but somebody can be meant.
    private func speaks(_ hit: Range<Int>, _ words: [Word], _ language: RenameLanguage) -> Bool {
        let at = hit.lowerBound, last = words[hit.upperBound - 1], after = hit.upperBound < words.count ? words[hit.upperBound] : nil
        guard last.end == last.range.upperBound else { return false }
        if isAddressed(hit, words, language) { return true }
        if at > 0, words[at].gap == " ", language.onlyPeople.contains(words[at - 1].key), words[at - 1].gap.contains(where: { "”’\"'»".contains($0) }),
           after.map({ $0.gap != " " || !$0.isCapitalised }) ?? true { return true }
        guard let after, after.gap == " ", language.onlyPeople.contains(after.key) || language.selves.contains(after.key) else { return false }
        // Not "the Marta sighed", nor "Port Marta sighed".
        return at == 0 || isFirst(at, words) || !words[at - 1].isCapitalised && !LanguageRules.articles.contains(words[at - 1].key.lowercased())
    }

    /// "My dear Marta," is what somebody says to her.
    private func isAddressed(_ hit: Range<Int>, _ words: [Word], _ language: RenameLanguage) -> Bool {
        func isDear(_ at: Int) -> Bool { language.dear.contains(words[at].key.lowercased()) }
        guard hit.lowerBound > 0, words[hit.lowerBound].gap == " ", isDear(hit.lowerBound - 1), words[hit.upperBound - 1].end == words[hit.upperBound - 1].range.upperBound,
              hit.upperBound == words.count || words[hit.upperBound].gap.first.map({ ",.!?;:”’\"—".contains($0) }) ?? false else { return false }
        var at = hit.lowerBound - 1
        while at > 0, isDear(at - 1) { at -= 1 }
        return isFirst(at, words) || language.dearTo.contains(words[at - 1].key.lowercased())
    }

    /// "The Marta", "the ferry Marta", "lived in Marta", "the streets of Marta", "the train to Marta"
    private func isElsewhere(_ at: Int, _ words: [Word], _ tag: NLTag?, _ language: RenameLanguage) -> Bool {
        guard at > 0, !words[at].gap.isEmpty, words[at].gap.allSatisfy(\.isWhitespace), words[at].end == words[at].range.upperBound else { return false }
        let key = words[at - 1].key.lowercased(), near = words[max(0, at - 6)..<min(words.count, at + 5)].map { $0.key.lowercased() }
        if LanguageRules.articles.contains(key) || language.things.contains(key) { return true }
        if at > 1, language.of.contains(key), language.partsOfPlaces.contains(words[at - 2].key.lowercased()) { return true }
        // "The train to Marta", but not "the journey was new to Marta"
        let leading = words[max(0, at - 6)..<at - 1].map { $0.key.lowercased() }.split(whereSeparator: language.being.contains).last ?? []
        if language.to.contains(key), leading.contains(where: language.ways.contains) { return true }
        if language.beforePlaces.contains(key), near.contains(where: language.ways.contains) { return true }
        guard language.onlyBeforePlaces.contains(key) else { return false }
        // "Her disappointment in Marta" says nothing about a place.
        if at > 1, language.feltIn.contains(words[at - 2].key.lowercased()) { return false }
        // "He saw in Marta no sign of it"
        return tag != .personalName || near.contains { language.living.contains($0) || language.going.contains($0) || language.partsOfPlaces.contains($0) || language.things.contains($0) }
    }

    /// "In Marta", "left Marta", "went back to Marta"
    private func isBeforeAPlace(_ index: Int, _ words: [Word], _ language: RenameLanguage) -> Bool {
        let key = words[index].key.lowercased()
        if language.beforePlaces.contains(key) { return true }
        if index > 0, language.of.contains(key), language.partsOfPlaces.contains(words[index - 1].key.lowercased()) { return true }
        guard language.to.contains(key) else { return false }
        var at = index
        while at > 0, index - at < 4, words[at].gap.allSatisfy(\.isWhitespace) {
            at -= 1
            if language.going.contains(words[at].key.lowercased()) { return true }
        }
        return false
    }

    /// Whether the Mac takes this name for a place even where nothing points to one, as it does with "Paris".
    private mutating func isWellKnownPlace(_ name: String, _ language: RenameLanguage) -> Bool {
        if let known = wellKnownPlaces[name] { return known }
        let result = language.plainEndings.contains { ending in
            Words.read(name + ending).first.map { tagged($0, name + ending, .nameType, language.code) == .placeName } ?? false
        }
        wellKnownPlaces[name] = result
        return result
    }

    /// "A good Christian", "the last true Victor", "a model Christian": an article, or a word like it, opens a phrase
    /// that the name ends. A noun with a verb after it is no part of that phrase, as in "the letter frightened Marta".
    private func closesANounPhrase(_ hit: Range<Int>, _ words: [Word], _ plain: String, _ language: RenameLanguage) -> Bool {
        let index = hit.lowerBound, last = words[hit.upperBound - 1], after = hit.upperBound < words.count ? words[hit.upperBound] : nil
        guard index > 0, !words[index].gap.isEmpty, words[index].gap.allSatisfy(\.isWhitespace) else { return false }
        func key(_ at: Int) -> String { words[at].key.lowercased() }
        func tag(_ at: Int) -> NLTag? { tagged(words[at], plain, .lexicalClass, language.code) }
        let doesSomething = after.map { $0.gap == " " && $0.isLowercase && tag(hit.upperBound) == .verb } ?? false
        // "She knew that Marta slept", "all Marta's things"
        if language.that.contains(key(index - 1)), doesSomething { return false }
        if language.all.contains(key(index - 1)), last.end > last.range.upperBound { return false }
        if isAddressed(hit, words, language) { return false }

        var at = index, hasVerb = false
        while at > 0, at == index || words[at].gap.allSatisfy({ $0.isWhitespace || ",-\u{2010}\u{2011}".contains($0) }) {
            let isJoined = words[at].gap.count == 1 && !words[at].gap.allSatisfy(\.isWhitespace)
            at -= 1
            if LanguageRules.articles.contains(key(at)) || language.tellsApart.contains(key(at)) || tag(at) == .determiner {
                // "In the morning Marta walked": the phrase belongs to the word that opens the sentence, and she does something. A noun
                // has to stand right before her, for "in the good Christian lives a doubt" is about a good Christian.
                var from = at - 1
                while from > 0, tag(from) == .preposition, !isFirst(from, words), !words[from].gap.contains(","), tag(from - 1) == .noun, from > 1, tag(from - 2) == .determiner { from -= 3 }
                let opens = from >= 0 && tag(from) == .preposition && (isFirst(from, words) || words[from].gap.contains(","))
                let isAny = language.articles.map { [$0.consonant, $0.vowel].contains(key(at)) } ?? true
                return !(opens && !isAny && doesSomething && at < index - 1 && tag(index - 1) == .noun)
            }
            switch tag(at) {
            case .noun where hasVerb && !isJoined: return false
            case .verb: hasVerb = true
            case .noun, .adjective, .adverb, .number, .otherWord, nil: break
            default: return false
            }
        }
        return false
    }

    /// What the text itself says the name is: "the ferry, Marta," and "Marta (the horse)", "Marta the elder", "Marta & Sons".
    private func explained(_ hit: Range<Int>, _ words: [Word], _ plain: String, _ language: RenameLanguage) -> [RenamePlan.Reason] {
        func isAside(_ gap: String) -> Bool { gap.contains(",") || gap.contains("(") }
        func key(_ index: Int) -> String { words[index].key.lowercased() }
        var result: [RenamePlan.Reason] = []
        let around = words[max(0, hit.lowerBound - 6)..<min(words.count, hit.upperBound + 6)].map { $0.end > $0.range.upperBound ? "\($0.key)’s" : $0.key }
        let line = " " + around.joined(separator: " ").lowercased() + " "
        if language.sayings.contains(where: { line.contains(" \($0) ") && $0.contains(key(hit.lowerBound)) }) { result.append(.mayBeASaying) }
        // "They crossed the river, Marta walked on" goes on with her. "The ferry, Marta, was late" doesn't.
        let goesOn = hit.upperBound < words.count && words[hit.upperBound].gap == " " && words[hit.upperBound].isLowercase
            && [.verb, .adverb].contains(tagged(words[hit.upperBound], plain, .lexicalClass, language.code)) && !words[hit.lowerBound].gap.contains("(")
        if isAside(words[hit.lowerBound].gap), hit.lowerBound > 0, !goesOn, language.things.contains(key(hit.lowerBound - 1)) { result.append(.mayBeAThing) }
        // "Her grandmother, Marta Vance," and "named it for Marta Vance"
        if isAside(words[hit.lowerBound].gap), hit.lowerBound > 0, !goesOn, language.relatives.contains(key(hit.lowerBound - 1)) { result.append(.mayBeAnother) }
        if hit.lowerBound > 1, ["for", "after"].contains(key(hit.lowerBound - 1)), words[max(0, hit.lowerBound - 5)..<hit.lowerBound - 1].contains(where: { language.naming.contains($0.key.lowercased()) }) {
            result.append(.mayBeAnother)
        }
        guard hit.upperBound < words.count else { return result }
        let next = words[hit.upperBound], near = hit.upperBound..<min(words.count, hit.upperBound + 4)
        if isAside(next.gap), near.contains(where: { index in
            language.things.contains(key(index)) && words[near.lowerBound..<index + 1].dropFirst().allSatisfy { $0.gap == " " }
        }) { result.append(.mayBeAThing) }
        let afterThe = LanguageRules.articles.contains(key(hit.upperBound)) && next.gap == " " ? hit.upperBound + 1 : hit.upperBound
        let isSameSentence = !next.gap.contains { ".!?…“”„«»\"\u{2028}".contains($0) }
        if isSameSentence, afterThe < words.count, language.tellsApart.contains(key(afterThe)), afterThe > hit.upperBound || next.isCapitalised { result.append(.mayBeAnother) }
        // "Marta Vance, her grandmother," and "Marta Vance had been her great aunt", but not "Marta, her aunt’s guest,"
        var said = hit.upperBound
        while next.gap == " ", said < words.count, words[said].gap == " ", language.being.contains(key(said)) || said == hit.upperBound && key(said) == "had" { said += 1 }
        if said < words.count, next.gap == ", " || said > hit.upperBound && words[said].gap == " ", language.tellsApart.contains(key(said)) {
            let further = said..<min(words.count, said + 4)
            if let at = further.first(where: { language.relatives.contains(key($0)) }), words[at].end == words[at].range.upperBound,
               words[further.lowerBound..<at + 1].dropFirst().allSatisfy({ $0.gap == " " }) { result.append(.mayBeAnother) }
        }
        if next.gap == " ", next.key.allSatisfy(\.isNumber) { result.append(.mayBeAnother) }
        // "Marta is a small village", "Jack of all trades"
        if next.gap == " ", language.being.contains(key(hit.upperBound)), words[near].contains(where: { language.things.contains($0.key.lowercased()) }) {
            result.append(.mayBeAThing)
        }
        if next.gap == " ", language.of.contains(key(hit.upperBound)) { result.append(.mayBeASaying) }
        if next.gap.contains("&") || isSameSentence && next.gap.contains(":") && next.isCapitalised { result.append(.besideAName) }
        return result
    }

    private func isFirst(_ index: Int, _ words: [Word]) -> Bool {
        index == 0 || words[index].gap.contains { ".!?…“„«‘\"':\u{2028}—–".contains($0) }
    }

    private func mayBeANoun(_ word: Word, _ plain: String, _ language: LanguageTag) -> Bool {
        guard LanguageRules.isEnglish(language.name.string) else { return true }
        return [nil, .noun, .adjective, .otherWord].contains(tagged(word, plain, .lexicalClass, "en"))
    }

    private func tagged(_ word: Word, _ plain: String, _ scheme: NLTagScheme, _ language: String) -> NLTag? {
        tagger.tag(at: word.range.lowerBound, in: plain, scheme, language: language)
    }

    /// Whether the tagger knows this language. Without that a place is taken for a person and nothing says so.
    private mutating func hasWordData(_ language: RenameLanguage) -> Bool {
        if let known = wordData[language.code] { return known }
        let result = tagger.hasWordData(language.code, asking: language.knownAnswers)
        wordData[language.code] = result
        return result
    }

    /// Bold or italic that is only for the name, or that changes inside one of its words.
    private func marks(_ block: TextBlock, _ range: Range<Int>, _ plain: String) -> [RenamePlan.Reason] {
        var runs: [(range: Range<Int>, marks: Marks)] = [], offset = 0
        for inline in block.inlines {
            if case .text(_, let marks) = inline { runs.append((offset..<offset + inline.length, marks)) }
            offset += inline.length
        }
        var result: [RenamePlan.Reason] = []
        for (one, two) in zip(runs, runs.dropFirst()) where range.contains(two.range.lowerBound) && range.lowerBound < two.range.lowerBound {
            let around = plain.words(at: one.range.upperBound - 1..<two.range.lowerBound + 1)
            if around.allSatisfy(\.isLetter), !result.contains(.marksInside) { result.append(.marksInside) }
        }
        let own = runs.filter { $0.range.overlaps(range) }
        if own.contains(where: { !$0.marks.styles.isDisjoint(with: [.emphasis, .underline]) }), let low = own.first?.range.lowerBound, let high = own.last?.range.upperBound,
           Words.read(plain.words(at: low..<high)).count <= Words.read(plain.words(at: range)).count + 1, runs.count > own.count {
            result.append(.inItalics)
        }
        return result
    }
}
