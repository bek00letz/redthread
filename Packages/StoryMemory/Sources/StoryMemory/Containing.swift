import Foundation
import ProjectModel

/// Finds which place is inside which, only where words say so.
struct Containing {
    let blocks: [ReadBlock]
    let places: [Int: [(hit: Hit, id: ItemID)]]
    let forms: Forms
    let dates: (Hit) -> Set<String>

    func find(
        claims: [Claim], rules: AuthorRules, place: (String) -> ItemID?
    ) -> (containments: [Containment], open: [Containment]) {
        var edges: [Containment] = []
        func add(_ edge: Containment) {
            guard edge.inner != edge.outer else { return }
            if let index = edges.firstIndex(where: { $0.inner == edge.inner && $0.outer == edge.outer }) {
                let old = edges[index].judgement
                if (edge.judgement.certainty, edge.judgement.reasons.count) > (old.certainty, old.reasons.count) { edges[index] = edge }
            } else {
                edges.append(edge)
            }
        }
        for item in rules.items {
            if let outer = item.within { add(Containment(inner: item.id, outer: outer, judgement: .author, evidence: [])) }
        }
        let answers = rules.inside.sorted { $0.key.joined(separator: "\n") < $1.key.joined(separator: "\n") }
        for (pair, isInside) in answers where isInside {
            guard let inner = place(pair[0]), let outer = place(pair[1]) else { continue }
            add(Containment(inner: inner, outer: outer, judgement: .author, evidence: []))
        }
        for index in places.keys.sorted() {
            let hits = places[index]!.sorted { $0.hit.first < $1.hit.first }
            for (inner, outer) in zip(hits, hits.dropFirst()) {
                guard let reasons = said(inner.hit, outer.hit) else { continue }
                add(Containment(
                    inner: inner.id, outer: outer.id, judgement: Judgement(.likely, reasons),
                    evidence: [passage(from: inner.hit, to: outer.hit)]
                ))
            }
        }
        for claim in claims {
            for said in claim.suggestion.inside {
                guard let one = Form(written: said.inner), let two = Form(written: said.outer),
                      let inner = place(one.key), let outer = place(two.key) else { continue }
                var reasons: [Reason] = [.modelSuggests]
                let evidence = quoted(said.quote, naming: one, two, in: claim.blocks)
                let containsName = one.words.count > two.words.count && Array(one.words.prefix(two.words.count)) == two.words
                if containsName { reasons.append(.nameContainsPlace) }
                // A claim whose words are not in the text is dropped, unless the name itself gives a reason to ask.
                guard evidence != nil || containsName else { continue }
                add(Containment(inner: inner, outer: outer, judgement: Judgement(.question, reasons), evidence: evidence.map { [$0] } ?? []))
            }
        }
        for (pair, isInside) in answers where !isInside {
            guard let inner = place(pair[0]), let outer = place(pair[1]) else { continue }
            edges.removeAll { $0.inner == inner && $0.outer == outer }
        }
        return settle(edges)
    }

    /// A place has one direct surrounding place. Where the text gives two, one must be inside the other, or it is a question.
    private func settle(_ edges: [Containment]) -> (containments: [Containment], open: [Containment]) {
        var kept: [Containment] = [], open = edges.filter { $0.judgement.certainty == .question }
        func reaches(_ from: ItemID, _ to: ItemID, _ edges: [Containment]) -> Bool {
            var seen: Set<ItemID> = [], waiting = [from]
            while let next = waiting.popLast() {
                if next == to { return true }
                if seen.insert(next).inserted { waiting += edges.filter { $0.inner == next }.map(\.outer) }
            }
            return false
        }
        // What the author said was added first and comes first.
        let believed = edges.filter { $0.judgement.certainty > .question }
        for edge in believed {
            let clashes = believed.contains { other in
                other.inner == edge.inner && other.outer != edge.outer && !reaches(other.outer, edge.outer, believed)
                    && !reaches(edge.outer, other.outer, believed)
            }
            if edge.judgement != .author, clashes || reaches(edge.outer, edge.inner, believed) || reaches(edge.outer, edge.inner, kept) {
                var edge = edge
                edge.judgement = edge.judgement.lowered(to: .question, because: .conflictsWithAnotherPlace)
                open.append(edge)
            } else {
                kept.append(edge)
            }
        }
        return (kept, open)
    }

    /// Why the words between two places seem to say that the first is in the second. Nil when they do not. It may
    /// still be a dream, a lie or a mistake of someone's, so it is never more than likely.
    private func said(_ inner: Hit, _ outer: Hit) -> [Reason]? {
        let block = blocks[inner.block]
        guard block.isEnglish, !block.words[inner.last].hasEnding, !block.words[outer.last].hasEnding else { return nil }
        let between = Array(block.words[(inner.last + 1)..<outer.first])
        let gaps = between.map(\.gap) + [block.words[outer.first].gap]
        guard gaps.dropFirst().allSatisfy({ $0 == " " }), gaps[0] == " " || gaps[0] == ", " else { return nil }
        var middle = between.map(\.key)
        if middle.last == "the" { middle.removeLast() }
        guard let last = middle.popLast(), LanguageRules.insideWords.contains(last),
              !isPartOfMore(inner), !isPartOfMore(outer) else { return nil }
        if middle.isEmpty { return [.textSaysInside] }
        guard gaps[0] == " ", middle.count == 1, LanguageRules.placingVerbs.contains(middle[0]) else { return nil }
        let opens = block.words[inner.first].startsSentence(after: inner.first > 0 ? block.words[inner.first - 1] : nil)
        let end = block.words[outer.last].end
        let rest = block.text.words(at: end..<block.text.utf16.count)
        return opens && rest.hasPrefix(".") ? [.textSaysInside, .wholeSentence] : [.textSaysInside]
    }

    private func isPartOfMore(_ hit: Hit) -> Bool {
        forms.all.contains { form in
            form.hits.contains(hit) && forms.doubt(about: hit, of: form, dates: dates(hit))?.1 == .partOfALongerName
        }
    }

    private func passage(from first: Hit, to last: Hit) -> Passage {
        let block = blocks[first.block]
        let range = block.words[first.first].range.lowerBound..<block.words[last.last].range.upperBound
        return Passage(block: block.id, range: range, quote: ExactString(block.text.words(at: range)))
    }

    /// The model's quote, if it is really there, names both places and speaks of being in something.
    private func quoted(_ quote: String, naming one: Form, _ two: Form, in range: Range<Int>) -> Passage? {
        let words = Words.read(quote).map(\.key)
        guard words.count > 1 else { return nil }
        for index in range {
            let block = blocks[index]
            guard block.words.count >= words.count else { continue }
            for start in 0...(block.words.count - words.count) where block.words[start].key == words[0] {
                let end = start + words.count
                guard block.words[start..<end].map(\.key) == words else { continue }
                func names(_ form: Form) -> Bool {
                    forms.hits(of: form, in: index..<(index + 1)).contains { $0.first >= start && $0.last < end }
                }
                guard names(one), names(two) else { continue }
                // "Holm, ten miles east of Vik" names both and puts neither inside the other.
                if block.isEnglish, LanguageRules.insideWords.isDisjoint(with: words.map { $0.lowercased() }) { continue }
                let place = block.words[start].range.lowerBound..<block.words[end - 1].range.upperBound
                return Passage(block: block.id, range: place, quote: ExactString(block.text.words(at: place)))
            }
        }
        return nil
    }
}
