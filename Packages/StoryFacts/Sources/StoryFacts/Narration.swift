import ProjectModel
import StoryMemory
import StoryTime

/// What the author said of who tells some of the book by "I". It always wins.
public struct TellingAnswer: Hashable, Sendable {
    public enum Place: Hashable, Sendable { case section(SectionID), scene(SceneID) }

    /// The decision that says so.
    public var id: DecisionID
    /// What it was said of. What was said of a scene counts more than what was said of its chapter.
    public var places: [Place]
    /// Whoever tells it, and with it whatever else the same one tells. Nil if all that is said is that it is somebody else.
    public var who: ItemID?

    public init(_ id: DecisionID, at places: [Place], by who: ItemID?) { (self.id, self.places, self.who) = (id, places, who) }
}

/// Which parts of the book are told by "I", and by whom. This is the one answer to that, for everything that asks.
///
/// Nothing is certain here but the words. So parts have one narrator only if nothing in the book speaks against it, and where
/// it can't be told whether somebody tells at all, nobody is said to. "I" is no name: it is in no entity, and no rename finds it.
public struct Narration: Sendable {
    public enum Voice: Hashable, Sendable {
        /// Somebody tells it as "I". Without a name they are `Who.narrator`, with the section they tell first.
        case told(by: Who)
        /// Nobody says "I" but in speech.
        case nobody
        /// There is an "I", and it isn't clear whether somebody tells by it, or who.
        case unclear
    }

    /// A chapter, or as much of it as one person tells: a letter, a day in a diary.
    public struct Part: Sendable {
        public let section: SectionID
        public internal(set) var voice: Voice = .nobody
        /// How many words it has outside speech, and how many of them are "I", "me" or "my".
        public internal(set) var words = 0, own = 0
        var pages: Range<Int>
        var heading: Heading?
        /// The heading is a line of the text, and not a title.
        var isInText = false
        /// People the story names there as somebody else.
        var others: Set<ItemID> = []
        /// Who the narrator says they are.
        var called: Set<ItemID> = []
        /// Somebody speaks there without quotation marks, so an "I" may be theirs.
        var hasPlainSpeech = false
        /// Whom others speak to by name there where the narrator answers in the next paragraph, and whom the narrator speaks to.
        var answered: [ItemID: Int] = [:], spokenTo: [ItemID: Int] = [:]
        /// The author said that somebody else tells it, or who it is.
        var apart: DecisionID?, named: ItemID?
        /// What the author can say that of. Nil for a letter in a chapter, which has no place of its own.
        var place: TellingAnswer.Place?
        /// The same for all that one narrator tells. Nil where nobody can say.
        var group: String?
    }

    public internal(set) var parts: [Part] = []
    private var partOfPage: [Int: Int] = [:]

    /// Everybody who tells something, with the sections they do it in. In the order they begin.
    public var tellers: [(who: Who, sections: [SectionID])] {
        parts.reduce(into: []) { result, part in
            guard case .told(let who) = part.voice else { return }
            if let index = result.firstIndex(where: { $0.who == who }) {
                if result[index].sections.last != part.section { result[index].sections.append(part.section) }
            } else {
                result.append((who, [part.section]))
            }
        }
    }

    func voice(ofPage number: Int) -> Voice { partOfPage[number].map { parts[$0].voice } ?? .nobody }

    /// What tells a story. In letters, speech and scripts somebody else's "I" is meant.
    static let kinds: Set<BlockKind> = [.paragraph, .verse]

    /// How many "I", "me" and "my" make a narrator. With fewer nobody can say: the chapter is mostly a letter, or too short, or
    /// somebody thinks a few words of their own in a chapter told by "she".
    private enum Enough {
        // Of 108 parts longer than 300 words in two novels told by "I", 94 have 15 to 101 for 1,000 words outside speech. The others
        // have as few as 3, where the narrator watches or says "we". Two novels told by "she" had none, and invented stories up to 11.
        static let words = 4, inThousand = 15
        /// Where two thirds of the chapters without a heading of this sort are surely told by "I", the others need no more than this.
        static let amongOthers = 5
        /// Where a heading says who tells, the "I" is theirs.
        static let underHeading = 2
    }

    /// Nobody tells anything.
    public init() {}

    init(_ finders: [Finder], _ record: StoryRecord, _ project: Project, _ answers: [TellingAnswer]) {
        divide(finders, record, project, answers)
        for index in parts.indices { count(index, finders, record) }
        settle()
        for (number, part) in parts.enumerated() { for page in part.pages { partOfPage[page] = number } }
    }

    // MARK: Parts

    /// A part begins with a chapter, with every heading that says who tells, and with a scene the author said something of. What stands
    /// in a chapter that began without a heading ends with its scene.
    private mutating func divide(_ finders: [Finder], _ record: StoryRecord, _ project: Project, _ answers: [TellingAnswer]) {
        // The last word counts.
        var apart: [TellingAnswer.Place: DecisionID] = [:], named: [TellingAnswer.Place: ItemID] = [:], isApart = false
        for answer in answers { for place in answer.places { if let who = answer.who { named[place] = who } else { apart[place] = answer.id } } }
        func isAnswered(_ place: TellingAnswer.Place) -> Bool { apart[place] != nil || named[place] != nil }
        // A chapter the author said it of is a part as well while it has no text. So it counts from its first "I" on, and whatever else the
        // same one tells keeps its narrator when somebody empties the chapter it was said of.
        let written = Set(finders.map(\.page.section)), order = project.outline.all
        var empty = order.enumerated().filter { !written.contains($1) && isAnswered(.section($1)) && project.sections[$1] != nil }[...]
        func addEmpty(before section: SectionID?, _ page: Int) {
            let end = section.flatMap(order.firstIndex) ?? order.count
            while let next = empty.first, next.offset < end {
                empty.removeFirst()
                let place = TellingAnswer.Place.section(next.element)
                parts.append(Part(section: next.element, pages: page..<page, apart: apart[place], named: named[place], place: place))
            }
        }
        defer { addEmpty(before: nil, finders.count) }
        for (number, finder) in finders.enumerated() {
            if !empty.isEmpty, parts.last?.section != finder.page.section { addEmpty(before: finder.page.section, number) }
            let page = finder.page, last = parts.last, isNew = last?.section != page.section
            func heading(_ text: String) -> Heading? { Heading(text, page.language, page.world, record) }
            let isScene = isNew || finders[number - 1].page.source.sceneInSection != page.source.sceneInSection
            let scenes = project.sections[page.section]?.scenes ?? [], scene = scenes.indices.contains(page.source.sceneInSection - 1) ? scenes[page.source.sceneInSection - 1] : nil
            let own = isScene ? scene.map { TellingAnswer.Place.scene($0.id) }.flatMap { isAnswered($0) ? $0 : nil } : nil
            var found = Heading.isHeading(page) ? heading(page.text) : nil, isInText = found != nil
            // A piece of writing by nobody in particular only ends somebody's.
            if let one = found, one.key == nil, !isNew, last?.heading?.kind != .writing { found = nil }
            if found == nil, isScene, let scene {
                found = heading(scene.title.string).flatMap { $0.key == nil ? nil : $0 }
                isInText = false
            }
            func begin() {
                parts.append(Part(section: page.section, pages: number..<number, heading: found, isInText: isInText))
                let place = own ?? .section(page.section)
                if own != nil || !isInText || isNew { (parts[parts.count - 1].apart, parts[parts.count - 1].named, parts[parts.count - 1].place) = (apart[place], named[place], place) }
            }
            if isNew || own != nil || isScene && isApart {
                var above: SectionID? = page.section
                while found == nil, let id = above {
                    found = project.sections[id].flatMap { heading($0.header.title.string) }.flatMap { $0.key == nil ? nil : $0 }
                    above = project.outline.parent(of: id)
                    isInText = false
                }
                begin()
                isApart = own != nil
            } else if found != nil {
                // What a chapter begins with is its heading.
                if last!.own == 0, last!.words == 0, last!.heading == nil { parts[parts.count - 1].heading = found; parts[parts.count - 1].isInText = isInText } else { begin() }
            } else if isScene, last!.heading != nil, let first = parts.first(where: { $0.section == page.section }), first.heading == nil {
                begin()
            }
            let index = parts.count - 1
            parts[index].pages = parts[index].pages.lowerBound..<number + 1
            if Self.kinds.contains(page.kind), !page.source.isAside, !isInText { parts[index].words += page.tokens.count }
        }
    }

    private mutating func count(_ index: Int, _ finders: [Finder], _ record: StoryRecord) {
        var words = 0, own = 0, quoted = 0, named: [ItemID: (count: Int, isThemselves: Bool, speaks: Bool)] = [:], plain = 0
        for number in parts[index].pages {
            let finder = finders[number], page = finder.page
            for one in finder.named() where one.name.isSure {
                let old = named[one.name.item] ?? (0, false, false)
                named[one.name.item] = (old.count + 1, old.isThemselves || one.isThemselves, old.speaks || one.speaks)
            }
            guard Self.kinds.contains(page.kind), !page.source.isAside, !Heading.isHeading(page) else { continue }
            for one in finder.spokenTo() {
                if one.by != nil, one.by == finder.narrator {
                    parts[index].spokenTo[one.who, default: 0] += 1
                } else if number + 1 < finders.count, finders[number + 1].page.scene == page.scene, let first = finders[number + 1].turns?.first, first == finder.narrator, finder.turns?.last != first {
                    parts[index].answered[one.who, default: 0] += 1
                }
            }
            quoted += page.stretches.count(where: \.isQuoted)
            for (at, token) in page.tokens.enumerated() where !page.stretches[token.stretch].isQuoted {
                words += 1
                if page.isNarrator(at) { own += 1 }
                if page.isPlainSpeech(at) { plain += 1 }
                if let name = page.ownName(at) { parts[index].called.insert(name) }
            }
        }
        (parts[index].words, parts[index].own) = (words, own)
        // "When I asked, he answered." looks the same, in a book that has its marks around everything else.
        parts[index].hasPlainSpeech = plain > 1 && plain * 3 > quoted
        parts[index].others = Set(named.filter { $1.speaks || $1.count > 1 && $1.isThemselves }.keys).subtracting(parts[index].called)
    }

    // MARK: Who tells

    private mutating func settle() {
        /// All that one narrator tells. The first is whoever tells where nothing says otherwise.
        struct Group { var key: String, parts: [Int] = [], heading: ItemID? = nil, author: ItemID? = nil }
        var groups = [Group(key: "")], resumed: String?, name: ItemID?
        func group(_ key: String, _ who: ItemID? = nil) -> Int {
            if let index = groups.firstIndex(where: { $0.key == key }) { return index }
            groups.append(Group(key: key, heading: who))
            return groups.count - 1
        }
        func tells(_ part: Part, _ inThousand: Int) -> Bool { part.own >= Enough.words && part.own * 1_000 >= inThousand * part.words && !part.hasPlainSpeech }
        let plain = parts.filter { $0.heading == nil && $0.words > 0 }, isUsual = plain.count { tells($0, Enough.inThousand) } * 3 >= plain.count * 2
        for index in parts.indices {
            let part = parts[index], isAnswered = part.apart != nil || part.named != nil
            // What the author said of it still holds for whatever else the same one tells.
            guard part.own > 0 || part.named != nil else { continue }
            var heading = part.heading
            if part.own > 0 { parts[index].voice = .unclear }
            if part.own > 0, !isAnswered {
                let isUnderHeading = part.heading?.key != nil && (part.isInText || [.told, .resumed].contains(part.heading?.kind))
                guard isUnderHeading ? part.own >= Enough.underHeading && !part.hasPlainSpeech : tells(part, isUsual && part.heading == nil ? Enough.amongOthers : Enough.inThousand) else { continue }
                // Where the chapter goes on after a letter without saying so can't be seen.
                if part.isInText, parts.first(where: { $0.section == part.section })!.heading == nil { continue }
            }
            if let one = heading, one.kind == .name || one.kind == .writing, one.key == nil || one.who.map(part.others.contains) ?? false {
                // A chapter called "Ilse", or "Ilse's letter", in which somebody else tells what she does.
                if part.isInText, !isAnswered { continue }
                heading = nil
            }
            // Whoever resumes told it before, unless somebody has begun under that name.
            if part.apart == nil, let one = heading, one.kind == .resumed, resumed == nil || resumed == one.key, !groups.contains(where: { $0.key == one.key }), !groups[0].parts.isEmpty {
                resumed = one.key
                name = one.who
                heading = nil
            }
            let own = part.apart.map { group("\($0)") } ?? heading.flatMap { one in one.key.map { group($0, one.who) } } ?? 0
            parts[index].group = groups[own].key
            if groups[own].author == nil { groups[own].author = part.named }
            if part.own > 0 { groups[own].parts.append(index) }
        }
        var taken: Set<SectionID> = []
        func tell(_ indices: [Int], by who: ItemID?) {
            guard let first = indices.first else { return }
            let section = parts[first].section
            // Two without a name who begin in one chapter couldn't be told from each other.
            guard who != nil || taken.insert(section).inserted else { return }
            for index in indices { parts[index].voice = .told(by: who.map(Who.item) ?? .narrator(section)) }
        }
        for (number, group) in groups.enumerated() {
            var called = group.parts.reduce(into: Set(number == 0 ? name.map { [$0] } ?? [] : [])) { $0.formUnion(parts[$1].called) }
            if called.isEmpty, let one = whoAnswers(group.parts) { called = [one] }
            if let author = group.author {
                // Where the story names them as somebody else, nobody has said who tells.
                func isOther(_ index: Int) -> Bool { number == 0 && parts[index].named == nil && parts[index].others.contains(author) }
                for index in group.parts where !isOther(index) { tell([index], by: parts[index].named ?? author) }
                for index in group.parts where isOther(index) { tell([index], by: nil) }
            } else if number > 0 {
                tell(group.parts, by: group.heading ?? (called.count == 1 ? called.first : nil))
            } else if let name = called.first, called.count == 1, let other = group.parts.first(where: { parts[$0].others.contains(name) }) {
                // Somebody else tells of them there, and may do so from then on.
                let own = group.parts.filter { $0 < other || parts[$0].called.contains(name) }
                tell(own, by: name)
                for index in group.parts where !own.contains(index) { tell([index], by: nil) }
            } else if called.count > 1 {
                for index in group.parts { tell([index], by: parts[index].called.count == 1 ? parts[index].called.first : nil) }
            } else {
                tell(group.parts, by: called.first)
            }
        }
    }

    /// Whoever answers as "I" when others say a name has that name: “Wait, Ilse!” and then “I can’t,” I said.
    private func whoAnswers(_ indices: [Int]) -> ItemID? {
        let all = indices.map { parts[$0] }, answered = all.reduce(into: [:]) { $0.merge($1.answered) { $0 + $1 } }
        // In two novels with seven narrators the right name was answered 18 times and the next one once. Nobody else had more than
        // two, and then two names had as many. Once alone was wrong as well.
        guard let most = answered.max(by: { $0.value < $1.value }), most.value > 1,
              answered.allSatisfy({ $0.key == most.key || $0.value * 3 <= most.value }), all.reduce(0, { $0 + ($1.spokenTo[most.key] ?? 0) }) * 3 <= most.value,
              !all.contains(where: { $0.others.contains(most.key) }) else { return nil }
        return most.key
    }

    // MARK: When the author says something

    /// Whether a section is theirs from its beginning on. What is said of a section is said of whoever begins it, and not of a letter in it.
    public func begins(_ section: SectionID, _ who: Who) -> Bool { parts.first { $0.section == section }?.voice == .told(by: who) }

    /// Who tells a section from its beginning on, for whoever wants to say it.
    public struct Teller: Hashable, Sendable {
        /// Nil if nobody tells it, or nobody can say.
        public let who: Who?
        /// The author said it of this section, and not only of another one that the same one tells.
        public let isSaid: Bool
        /// The author said no more than that it is somebody else.
        public let isApart: Bool
        /// There is an "I", and it isn't clear whose.
        public let isUnclear: Bool
    }

    public func teller(of section: SectionID) -> Teller {
        guard let part = parts.first(where: { $0.section == section }) else { return Teller(who: nil, isSaid: false, isApart: false, isUnclear: false) }
        let voice: Who? = if case .told(let who) = part.voice { who } else { nil }
        return Teller(who: part.named.map(Who.item) ?? voice, isSaid: part.named != nil, isApart: part.named == nil && part.apart != nil, isUnclear: part.named == nil && part.voice == .unclear)
    }

    /// All that the same one tells as whoever tells this section, if anybody does. What the author said of chapters one by one can be
    /// told by the same one too.
    private func parts(like section: SectionID) -> [Part] {
        guard let one = parts.first(where: { $0.section == section }), let group = one.group else { return [] }
        return parts.filter { part in
            if part.group == group { return true }
            if case .told = one.voice { return part.voice == one.voice }
            return false
        }
    }

    public func sections(like section: SectionID) -> [SectionID] { parts(like: section).map(\.section) }

    /// What to say it of when whoever tells this section is somebody else than was thought, so that it holds for all they tell. This
    /// section comes first.
    public func places(like section: SectionID) -> (all: Set<TellingAnswer.Place>, toSay: [TellingAnswer.Place]) {
        let same = parts(like: section)
        var said = Set(same.first { $0.section == section }.flatMap(\.group).map { [$0] } ?? []), toSay = [TellingAnswer.Place.section(section)]
        for part in same { if let group = part.group, let place = part.place, said.insert(group).inserted { toSay.append(place) } }
        return (Set(same.compactMap(\.place)), toSay)
    }

    /// Whom others speak to by name where "I" answers, most often first.
    public func whoMayTell(_ section: SectionID) -> [ItemID] {
        let all = Set(sections(like: section)), answered = parts.filter { all.contains($0.section) }.reduce(into: [:]) { $0.merge($1.answered) { $0 + $1 } }
        return answered.sorted { ($1.value, $0.key.description) < ($0.value, $1.key.description) }.map(\.key)
    }


    /// Where the same one tells next, or else told before, so that what was said of them can go on from there.
    /// - Parameters:
    ///   - isGone: the place is deleted, so wherever they tell will do. Otherwise only what was theirs because of this place.
    ///   - isHere: whether a section is still in the book.
    public func heir(of place: TellingAnswer.Place, in project: Project, isGone: Bool, isHere: (SectionID) -> Bool) -> SectionID? {
        let section: SectionID? = switch place {
        case .section(let id): id
        case .scene(let id): project.sections.values.first { $0.scenes.contains { $0.id == id } }?.id
        }
        guard let section, let index = parts.firstIndex(where: { $0.section == section && $0.group != nil }) else { return nil }
        let one = parts[index], who = teller(of: section).who, hasName = if case .item? = who { true } else { false }
        func isSame(_ part: Part) -> Bool {
            guard !part.isInText, isHere(part.section) else { return false }
            if part.group == one.group, part.voice == one.voice { return true }
            return isGone && hasName && teller(of: part.section).who == who
        }
        return (parts[index...].first(where: isSame) ?? parts[..<index].last(where: isSame))?.section
    }
}

extension Page {
    /// Whether a word is whoever tells the story, outside speech.
    func isNarrator(_ index: Int) -> Bool {
        has("narrator", index) && !stretches[tokens[index].stretch].isQuoted && (value("subject", index) != "i" || tokens[index].isCapitalised)
    }

    /// "I am going, he said." and "He said, I am going.": somebody says "I" without any marks around it.
    fileprivate func isPlainSpeech(_ index: Int) -> Bool {
        guard has("speak", index) else { return false }
        func isSomebody(_ at: Int) -> Bool { tokens.indices.contains(at) && (tokens[at].person != nil || ["he", "she", "i"].contains(value("subject", at) ?? "")) }
        func gap(_ at: Int) -> String { at < tokens.count ? tokens[at].gap : String(text.words(at: tokens[at - 1].end..<text.utf16.count)) }
        let isLast = isSomebody(index - 1)
        guard isLast || isSomebody(index + 1) && gap(index + 1) == " " else { return false }
        let low = isLast ? index - 1 : index, next = isLast ? index + 1 : index + 2
        func isPlain(_ gap: String, _ signs: String) -> Bool { gap.first.map(signs.contains) ?? false && !gap.contains { "“”„«»‘\"—–".contains($0) } }
        func saysI(_ range: Range<Int>) -> Bool { range.contains { isNarrator($0) && stretches[tokens[$0].stretch].sentence == stretches[tokens[index].stretch].sentence } }
        let isAfter = low > 0 && isPlain(gap(low), ",?!") && isPlain(gap(next), ".,") && (saysI(0..<low) || "?!".contains(gap(low).first!))
        let isBefore = (low == 0 || isPlain(gap(low), ".?!")) && isPlain(gap(next), ",:") && saysI(next..<tokens.count)
        return isAfter || isBefore
    }

    /// Who the narrator says they are: "My name is Tobin", "they called me Tobin", "I, Tobin Hale, ".
    fileprivate func ownName(_ index: Int) -> ItemID? {
        guard let name = tokens[index].person, name.isSure, !tokens[index].isPossessive, stretches[tokens[index].stretch].telling != .imagined, !isAsked(index) else { return nil }
        func isI(_ at: Int) -> Bool { at >= 0 && isNarrator(at) }
        let isNamed = has("be", index - 1) && has("name", index - 2) && isI(index - 3)
        let isCalled = tokens[index].gap == " " && (isI(index - 1) && has("call", index - 2) || has("call", index - 1) && has("be", index - 2) && isI(index - 3))
        let isBeside = isI(index - 1) && tokens[index].gap == ", " && tokens.indices.contains(index + 1) && tokens[index + 1].gap == ", " && value("subject", index - 1) == "i"
        return isNamed || isCalled || isBeside ? name.item : nil
    }
}
