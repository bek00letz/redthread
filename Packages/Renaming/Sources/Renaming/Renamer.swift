import Foundation
import NaturalLanguage
import ProjectModel
import StoryMemory

/// Finds every place a name is written, and decides which of them are surely it.
///
/// One rule comes before the others: only what the author settled is sure, and only if nothing beside it could make
/// it another name. Whatever is left over is put to the author, or left alone with the reason.
public struct Renamer: Sendable {
    private let languages: [String: RenameLanguage]

    public init(languages: [RenameLanguage] = [.english] + RenameLanguage.withEndings) {
        self.languages = Dictionary(languages.map { ($0.code, $0) }, uniquingKeysWith: { _, last in last })
    }

    /// - Parameter record: the memory's latest reading. Without one nobody is known, and little is sure.
    public func plan(_ name: NewName, in project: Project, record: StoryRecord) -> RenamePlan {
        var search = Search(name, project, record, languages)
        var plan = RenamePlan(name: name, project: project)
        for text in project.texts {
            for (group, entry) in search.entries(in: text) {
                switch group {
                case .sure: plan.sure.append(entry)
                case .look: plan.look.append(entry)
                case .leftAlone: plan.leftAlone.append(entry)
                }
            }
        }
        plan.nearby = search.nearby(plan.sure + plan.look)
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
    /// Forms of which the author said that everyone written this way is one person or place.
    private let onlyOne: Set<String>
    private let notNames: Set<String>
    private let blocks: [BlockID: TextBlock]
    private let ownCards: Set<ItemID>
    let verses: Set<BlockID>
    private let tagger = NLTagger(tagSchemes: [.lexicalClass])
    private var dates: [LanguageTag: Set<String>] = [:]

    init(_ name: NewName, _ project: Project, _ record: StoryRecord, _ languages: [String: RenameLanguage]) {
        self.name = name
        self.project = project
        self.record = record
        self.languages = languages
        let entity = record.entity(name.item), item = project.item(name.item)
        world = entity?.world ?? item?.world ?? project.worlds[0].id
        // Names the author was not shown are found too, and kept.
        let others = (entity?.names.map(\.text) ?? []) + (item.map { [$0.name.string] + $0.otherNames.map(\.text.string) } ?? [])
        var forms = name.forms
        for other in others where !forms.contains(where: { $0.old == other }) { forms.append(NameForm(.other, other, to: nil)) }
        patterns = forms.compactMap(Pattern.init).sorted { $0.words.count > $1.words.count }
        var known: [BlockID: [Known]] = [:]
        for entity in record.entities {
            for mention in entity.mentions {
                known[mention.passage.block, default: []].append(Known(range: mention.passage.range, item: entity.id, judgement: mention.judgement))
            }
        }
        self.known = known
        var pointedOut: Set<Passage> = [], onlyOne: Set<String> = [], notNames: Set<String> = []
        for answer in project.authorAnswers {
            switch answer {
            case .mention(let passage, let id) where project.item(id)?.id ?? id == name.item: pointedOut.insert(passage)
            case .onlyOne(let text, world): onlyOne.insert(text)
            case .notAName(let text, world): notNames.insert(text)
            default: break
            }
        }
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
            if let hit = Self.hit(patterns, words, at) {
                result.append(judge(hit, text, words, language))
                at = hit.words.upperBound
            } else {
                if let entry = nearly(words[at], text, language) { result.append(entry) }
                at += 1
            }
        }
        return result
    }

    static func hit(_ patterns: [Pattern], _ words: [Word], _ at: Int) -> Hit? {
        for pattern in patterns where at + pattern.words.count <= words.count {
            var hit = Hit(pattern: pattern, words: at..<at + pattern.words.count, letters: .same), cases: Set<Hit.Case> = []
            let fits = pattern.words.indices.allSatisfy { index in
                let word = words[at + index], expected = pattern.words[index]
                if word.key != expected.key {
                    if word.key.count > 1, word.key == expected.key.uppercased() { cases.insert(.shouted) }
                    else if word.key == expected.key.lowercased() { cases.insert(.lower) }
                    else { return false }
                } else if word.key != word.key.uppercased() { cases.insert(.same) }
                guard index > 0 else { return true }
                guard words[at + index - 1].end == words[at + index - 1].range.upperBound else { return false }
                let gap = word.gap, isLine = gap.contains { $0.isNewline || $0 == "\u{2028}" }
                if isLine { hit.isAcrossALine = true } else if gap != expected.gap { hit.isJoinedOtherwise = true }
                return !gap.isEmpty && gap.allSatisfy { $0.isWhitespace || "-.\u{2010}\u{2011}".contains($0) }
                    && (gap.contains(".") ? expected.gap.contains(".") : true)
            }
            guard fits else { continue }
            hit.letters = cases.count > 1 ? .mixed : cases.first ?? .same
            return hit
        }
        return nil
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
        if let section = text.section.flatMap({ project.sections[$0] }), Pieces.outsideTheStory.contains(section.header.role) {
            return result(.leftAlone, [.outsideTheStory])
        }
        if new == nil { return result(.leftAlone, [.kept]) }
        if hit.letters == .lower, hit.pattern.form.old != hit.pattern.form.old.lowercased() { return result(.leftAlone, [.withoutCapital]) }
        let before = hit.words.lowerBound > 0 ? words[hit.words.lowerBound - 1] : nil
        let after = hit.words.upperBound < words.count ? words[hit.words.upperBound] : nil
        if hit.words.count == 1, isDate(first, before, after, text.language) { return result(.leftAlone, [.date]) }

        var own: Judgement?, isPointedOut = false
        if case .block(let block) = text.place {
            isPointedOut = pointedOut.contains { $0.block == block && $0.range == named && $0.quote.string == plain.words(at: named) }
            for other in known[block] ?? [] where other.range.overlaps(named) && other.range.upperBound <= plain.utf16.count {
                let isSame = other.item == name.item || ownCards.contains(other.item)
                if isSame { own = other.judgement; continue }
                if other.range == named {
                    if other.judgement.certainty == .certain { return result(.leftAlone, [.someoneElse(other.item)]) }
                    doubts.append(.sharedWith([other.item]))
                } else if other.range.lowerBound <= named.lowerBound, other.range.upperBound >= named.upperBound {
                    // "Miss Hale" may be another Hale, or this one with a title.
                    let rest = words.filter { other.range.overlaps($0.range) && !named.overlaps($0.range) }
                    guard rest.allSatisfy({ LanguageRules.titles.contains($0.key.lowercased()) }) else {
                        return result(.leftAlone, [.partOfAnotherName(other.item)])
                    }
                    doubts.append(.sharedWith([other.item]))
                }
            }
        }
        if let before, before.key.count == 1, before.isCapitalised, first.gap.first == ".", hit.pattern.form.role == .last {
            guard before.key == fullName?.first?.key.prefix(1).description else { return result(.leftAlone, [.partOfAnotherName(nil)]) }
            doubts.append(.afterInitial)
        }

        doubts += self.doubts(hit, named, text, words, language)
        for other in sharing(hit.pattern.form) where !doubts.contains(.sharedWith([other])) { doubts.append(.sharedWith([other])) }
        switch text.place {
        case .block:
            if isPointedOut, doubts.allSatisfy(isAboutWhom) { return result(.sure, [.author]) }
            guard let own else { return result(.look, [.notInMemory] + doubts) }
            if own.certainty == .certain, doubts.isEmpty { return result(.sure, [.author]) }
            return result(.look, (own.certainty == .certain ? [] : [.memory(own)]) + doubts)
        case .itemName(let id), .itemOtherName(let id, _):
            let isWhole = range == 0..<plain.utf16.count
            return ownCards.contains(id) && isWhole ? result(.sure, [.itsOwnName]) : result(.look, [.notRead] + doubts)
        case .decisionName:
            let isWhole = range == 0..<plain.utf16.count
            return isWhole && !notNames.contains(plain) && sharing(hit.pattern.form).isEmpty ? result(.sure, [.itsOwnName]) : result(.look, [.notRead] + doubts)
        default:
            let isSettled = onlyOne.contains(hit.pattern.form.old) && !notNames.contains(hit.pattern.form.old)
            return isSettled && doubts.isEmpty ? result(.sure, [.author]) : result(.look, [.notRead] + doubts)
        }
    }

    /// Doubts about who is meant, which end when the author points at the words.
    private func isAboutWhom(_ reason: RenamePlan.Reason) -> Bool {
        switch reason {
        case .sharedWith, .mayBeAnother, .afterArticle, .afterTitle, .afterInitial, .mayBeAThing, .beforeANoun, .besideAName, .inItalics, .inQuotes, .memory: true
        default: false
        }
    }

    private var fullName: [Word]? { patterns.first { $0.form.role == .full }?.words }

    /// Others who have this name. Unless the author said that it is one person's, also as part of a longer one.
    private func sharing(_ form: NameForm) -> [ItemID] {
        let words = Words.read(form.old).map(\.key), isSettled = onlyOne.contains(form.old)
        return record.entities.filter { entity in
            entity.world == world && entity.id != name.item && !ownCards.contains(entity.id) && entity.names.contains { other in
                let theirs = Words.read(other.text).map(\.key)
                return theirs == words || !isSettled && entity.kind == .person && words.count == 1 && theirs.contains(words[0])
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
    private func doubts(_ hit: Hit, _ range: Range<Int>, _ text: PlacedText, _ words: [Word], _ language: RenameLanguage?) -> [RenamePlan.Reason] {
        let plain = text.text.string, first = words[hit.words.lowerBound], last = words[hit.words.upperBound - 1]
        var result: [RenamePlan.Reason] = []
        if language == nil || language!.namesTakeEndings { result.append(.language(text.language)) }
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

        // The words before and after.
        if let before, !first.gap.isEmpty, first.gap.allSatisfy(\.isWhitespace) || first.gap.first == "." && LanguageRules.titles.contains(before.key.lowercased()) {
            let key = before.key.lowercased(), startsSentence = isFirst(hit.words.lowerBound - 1, words)
            if LanguageRules.articles.contains(key) {
                result.append(.afterArticle)
            } else if language?.things.contains(key) ?? false, key != "in" || last.end == last.range.upperBound {
                result.append(.mayBeAThing)
            } else if language?.tellsApart.contains(key) ?? false {
                result.append(.mayBeAnother)
            } else if LanguageRules.titles.contains(key) {
                if hit.pattern.form.role == .last { result.append(.afterTitle) }
            } else if before.isCapitalised, before.key != "I", !startsSentence || !(language?.openers.contains(key) ?? false) {
                result.append(.besideAName)
            }
        }
        if let after, !after.gap.isEmpty, after.gap.allSatisfy(\.isWhitespace) {
            if after.isCapitalised, after.key != "I" {
                result.append(.besideAName)
            } else if last.end == last.range.upperBound, after.isLowercase, mayBeANoun(after, plain, text.language) {
                result.append(.beforeANoun)
            }
        }
        if let language { result += explained(hit.words, words, language) }
        if case .block(let id) = text.place, let block = blocks[id] { result += marks(block, range, plain) }
        return result
    }

    /// What the text itself says the name is: "the ferry, Marta," and "Marta (the horse)", "Marta the elder", "Marta & Sons".
    private func explained(_ hit: Range<Int>, _ words: [Word], _ language: RenameLanguage) -> [RenamePlan.Reason] {
        func isAside(_ gap: String) -> Bool { gap.contains(",") || gap.contains("(") }
        func key(_ index: Int) -> String { words[index].key.lowercased() }
        var result: [RenamePlan.Reason] = []
        if isAside(words[hit.lowerBound].gap), hit.lowerBound > 0, language.things.contains(key(hit.lowerBound - 1)) { result.append(.mayBeAThing) }
        guard hit.upperBound < words.count else { return result }
        let next = words[hit.upperBound], near = hit.upperBound..<min(words.count, hit.upperBound + 4)
        if isAside(next.gap), near.contains(where: { index in
            language.things.contains(key(index)) && key(index) != "in"
                && words[near.lowerBound..<index + 1].dropFirst().allSatisfy { $0.gap == " " }
        }) { result.append(.mayBeAThing) }
        let afterThe = LanguageRules.articles.contains(key(hit.upperBound)) && next.gap == " " ? hit.upperBound + 1 : hit.upperBound
        if afterThe < words.count, language.tellsApart.contains(key(afterThe)), afterThe > hit.upperBound || next.isCapitalised { result.append(.mayBeAnother) }
        if next.gap == " ", next.key.allSatisfy(\.isNumber) { result.append(.mayBeAnother) }
        if next.gap.contains("&") || next.gap.contains(":") && next.isCapitalised { result.append(.besideAName) }
        return result
    }

    private func isFirst(_ index: Int, _ words: [Word]) -> Bool {
        index == 0 || words[index].gap.contains { ".!?…“„«‘\"':\u{2028}—–".contains($0) }
    }

    private func mayBeANoun(_ word: Word, _ plain: String, _ language: LanguageTag) -> Bool {
        guard LanguageRules.isEnglish(language.name.string) else { return true }
        tagger.string = plain
        tagger.setLanguage(.english, range: plain.startIndex..<plain.endIndex)
        let place = String.Index(utf16Offset: word.range.lowerBound, in: plain)
        let (likely, _) = tagger.tagHypotheses(at: place, unit: .word, scheme: .lexicalClass, maximumCount: 3)
        return likely.isEmpty || likely.contains { [NLTag.noun, .adjective, .otherWord].map(\.rawValue).contains($0.key) && $0.value > 0.1 }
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
