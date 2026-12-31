/// A piece of text the author wrote, wherever it is: on the page, in a title or a note, or in an answer.
public enum TextPlace: Hashable, Sendable {
    case projectTitle
    /// Who wrote the book, as it stands on its title page.
    case projectAuthor
    /// A paragraph, also one in a footnote or caption.
    case block(BlockID)
    case sectionTitle(SectionID), sectionNote(SectionID)
    case sceneTitle(SceneID), sceneNote(SceneID)
    /// What VoiceOver reads for a picture.
    case pictureDescription(PictureID)
    case worldName(WorldID)
    /// A label for scenes and chapters, such as "Marta's week".
    case labelName(LabelID)
    case itemName(ItemID), itemOtherName(ItemID, Int), itemNote(ItemID)
    /// One of the names an answer to the memory is about.
    case decisionName(DecisionID, Int)
    /// A note of the author's on the pinboard. Clippings, links and PDFs are somebody else's words and never among these.
    case pinnedNote(PinID)
    /// What the author wrote on a thread between two pins.
    case pinnedThread(PinThreadID)

    /// What the author has in their head, wherever it is kept.
    public var isNote: Bool {
        switch self {
        case .sectionNote, .sceneNote, .itemNote, .labelName, .pinnedNote, .pinnedThread: true
        default: false
        }
    }
}

/// A piece of text with what is needed to read it.
public struct PlacedText: Hashable, Sendable {
    public var place: TextPlace
    /// Nil for what belongs to no section.
    public var section: SectionID?
    /// Nil for the title and author of a project, for labels and for what is on the pinboard, which can be about every world.
    public var world: WorldID?
    public var language: LanguageTag
    public var text: ExactString
}

extension Project {
    /// New words for some places in one piece of text.
    public struct NameChange: Hashable, Sendable {
        public struct Part: Hashable, Sendable {
            /// UTF-16 positions in the text as it was.
            public var range: Range<Int>
            public var new: ExactString

            public init(_ range: Range<Int>, _ new: ExactString) {
                self.range = range
                self.new = new
            }
        }

        public var place: TextPlace
        /// The whole text the change was made for. If it reads otherwise by now, nothing is changed.
        public var was: ExactString
        public var parts: [Part]

        public init(_ place: TextPlace, was: ExactString, parts: [Part]) {
            self.place = place
            self.was = was
            self.parts = parts
        }
    }

    /// Every piece of text the author wrote, in reading order, then the items, the answers, the labels and the author's words on the pinboard.
    public var texts: [PlacedText] {
        var result: [PlacedText] = [], copy = self
        copy.visitTexts {
            if !$0.text.isEmpty { result.append($0) }
            return nil
        }
        return result
    }

    /// Gives a person, place or thing another name as one change, in the places the author agreed to. The words keep
    /// their marks, such as italics, and an answer about a renamed passage goes on being about it.
    ///
    /// Throws `EditError.textChanged` and changes nothing if any of the texts is gone or reads otherwise by now.
    public mutating func rename(_ changes: [NameChange]) throws {
        var open: [TextPlace: NameChange] = [:]
        for change in changes {
            var parts = change.parts.sorted { $0.range.lowerBound < $1.range.lowerBound }
            if let other = open[change.place] {
                guard other.was == change.was else { throw EditError.textChanged }
                parts = (parts + other.parts).sorted { $0.range.lowerBound < $1.range.lowerBound }
            }
            let units = Array(change.was.string.utf16), isApart = zip(parts, parts.dropFirst()).allSatisfy { $0.range.upperBound <= $1.range.lowerBound }
            // A footnote or picture inside the words would be lost, and half a character can't be replaced.
            guard isApart, parts.allSatisfy({ part in
                !part.range.isEmpty && part.range.lowerBound >= 0 && part.range.upperBound <= units.count && !units[part.range].contains(0xFFFC)
                    && !UTF16.isTrailSurrogate(units[part.range.lowerBound])
                    && !(part.range.upperBound < units.count && UTF16.isTrailSurrogate(units[part.range.upperBound]))
            }) else { throw EditError.textChanged }
            open[change.place] = NameChange(change.place, was: change.was, parts: parts)
        }
        let blocks = open
        var copy = self
        copy.visitTexts { text in
            guard let change = open[text.place], change.was == text.text else { return nil }
            open[text.place] = nil
            return change.parts
        }
        guard open.isEmpty else { throw EditError.textChanged }
        for index in copy.decisions.indices {
            for number in copy.decisions[index].passages.indices {
                guard let change = blocks[.block(copy.decisions[index].passages[number].block)] else { continue }
                copy.decisions[index].passages[number].follow(change)
            }
        }
        self = copy
    }

    /// Goes through every text, and replaces the parts it is given. The one place that knows where words can be.
    private mutating func visitTexts(_ visit: (PlacedText) -> [NameChange.Part]?) {
        func read(_ text: inout ExactString, _ place: TextPlace, _ section: SectionID?, _ world: WorldID?, _ language: LanguageTag) {
            if let parts = visit(PlacedText(place: place, section: section, world: world, language: language, text: text)) {
                text = text.replacing(parts)
            }
        }
        read(&title, .projectTitle, nil, nil, language)
        read(&author, .projectAuthor, nil, nil, language)
        for id in outline.all {
            guard let section = sections[id] else { continue }
            let world = world(of: id), language = language(of: id)
            func read(_ block: inout TextBlock, in outer: LanguageTag) {
                let own = block.header.language ?? outer
                let parts = visit(PlacedText(place: .block(block.id), section: id, world: world, language: own, text: ExactString(block.plainText)))
                var inlines = block.inlines
                for index in inlines.indices {
                    switch inlines[index] {
                    case .text, .unknown: break
                    case .footnote(let footnote):
                        var content = footnote.content
                        for index in content.indices { read(&content[index], in: own) }
                        inlines[index] = .footnote(Footnote(id: footnote.id, content: content, extras: footnote.extras))
                    case .picture(var picture):
                        readText(&picture.alternativeText, .pictureDescription(picture.id), own)
                        for index in picture.caption.indices { read(&picture.caption[index], in: own) }
                        inlines[index] = .picture(picture)
                    }
                }
                if inlines != block.inlines { block.setInlines(inlines) }
                if let parts { block.replace(parts) }
            }
            func readText(_ text: inout ExactString, _ place: TextPlace, _ own: LanguageTag) {
                if let parts = visit(PlacedText(place: place, section: id, world: world, language: own, text: text)) { text = text.replacing(parts) }
            }
            func read(_ record: inout SceneRecord) {
                readText(&record.title, .sceneTitle(record.id), language)
                readText(&record.note, .sceneNote(record.id), language)
            }
            var header = section.header, opening = section.opening, scenes = section.scenes
            readText(&header.title, .sectionTitle(id), language)
            readText(&header.note, .sectionNote(id), language)
            for index in header.absorbedSections.indices {
                let old = header.absorbedSections[index].id
                readText(&header.absorbedSections[index].title, .sectionTitle(old), language)
                readText(&header.absorbedSections[index].note, .sectionNote(old), language)
            }
            for index in header.absorbedScenes.indices { read(&header.absorbedScenes[index]) }
            for index in opening.indices { read(&opening[index], in: language) }
            for index in scenes.indices {
                var scene = scenes[index].header, blocks = scenes[index].blocks
                read(&scene.record)
                for index in scene.absorbed.indices { read(&scene.absorbed[index]) }
                for index in blocks.indices { read(&blocks[index], in: language) }
                scenes[index] = ProjectScene(header: scene, blocks: blocks)
            }
            let new = ProjectSection(header: header, opening: opening, scenes: scenes)
            if new != section { sections[id] = new }
        }
        for index in worlds.indices { read(&worlds[index].name, .worldName(worlds[index].id), nil, worlds[index].id, language) }
        func read(_ item: inout StoryItem, in world: WorldID, _ language: LanguageTag) {
            read(&item.name, .itemName(item.id), nil, world, language)
            for index in item.otherNames.indices {
                read(&item.otherNames[index].text, .itemOtherName(item.id, index), nil, world, item.otherNames[index].language ?? language)
            }
            read(&item.note, .itemNote(item.id), nil, world, language)
            for index in item.absorbed.indices { read(&item.absorbed[index], in: world, language) }
        }
        for index in items.indices { read(&items[index], in: items[index].world, language) }
        for index in decisions.indices {
            for name in decisions[index].names.indices {
                read(&decisions[index].names[name], .decisionName(decisions[index].id, name), nil, decisions[index].world, language)
            }
        }
        for index in labels.indices { read(&labels[index].name, .labelName(labels[index].id), nil, nil, language) }
        for pin in board?.pins ?? [] {
            guard case .note(var words) = pin.shows else { continue }
            let before = words
            read(&words, .pinnedNote(pin.id), nil, nil, language)
            if words != before { try? updatePin(pin.id) { $0.shows = .note(words) } }
        }
        for thread in board?.threads ?? [] {
            var label = thread.label
            read(&label, .pinnedThread(thread.id), nil, nil, language)
            if label != thread.label { try? labelThread(thread.id, label) }
        }
    }
}

extension ExactString {
    fileprivate func replacing(_ parts: [Project.NameChange.Part]) -> ExactString {
        var units = Array(string.utf16)
        for part in parts.reversed() { units.replaceSubrange(part.range, with: part.new.string.utf16) }
        return ExactString(String(decoding: units, as: UTF16.self))
    }
}

extension TextBlock {
    /// New words take the marks of the first character they replace.
    fileprivate mutating func replace(_ parts: [Project.NameChange.Part]) {
        for part in parts.reversed() {
            let marks = slice(part.range).lazy.compactMap { if case .text(_, let marks) = $0 { marks } else { nil } }.first ?? .none
            setInlines(slice(0..<part.range.lowerBound) + [.text(part.new, marks)] + slice(part.range.upperBound..<length))
        }
    }
}

extension Passage {
    /// Where these words are after `Project.rename`, and what they are by then.
    public func following(_ changes: [Project.NameChange]) -> Passage {
        var copy = self
        if let change = changes.first(where: { $0.place == .block(block) }) { copy.follow(change) }
        return copy
    }

    /// Goes along with a rename in its paragraph. The quote changes only if whole names in it did and it was true before.
    fileprivate mutating func follow(_ change: Project.NameChange) {
        let old = Array(change.was.string.utf16), new = Array(change.was.replacing(change.parts).string.utf16)
        func moved(_ offset: Int) -> Int {
            var growth = 0
            for part in change.parts {
                let length = part.new.length
                if offset >= part.range.upperBound { growth += length - part.range.count; continue }
                if offset > part.range.lowerBound { return part.range.lowerBound + growth + min(offset - part.range.lowerBound, length) }
                break
            }
            return offset + growth
        }
        let before = range, wasTrue = range.upperBound <= old.count && old[range].elementsEqual(quote.string.utf16)
        range = moved(range.lowerBound)..<max(moved(range.lowerBound), moved(range.upperBound))
        let touched = change.parts.filter { $0.range.overlaps(before) }
        if wasTrue, !touched.isEmpty, touched.allSatisfy({ before.lowerBound <= $0.range.lowerBound && $0.range.upperBound <= before.upperBound }) {
            quote = ExactString(String(decoding: new[range], as: UTF16.self))
        }
    }
}
