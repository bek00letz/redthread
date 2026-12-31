import ProjectModel
import StoryMemory

/// Everything the text says about time, in reading order. A cache: it can always be worked out again.
public struct TimeReading: Sendable {
    public internal(set) var expressions: [TimeExpression] = []
    /// Numbers and words that could be a date and that no rule understood, in reading order. They are on no timeline
    /// and raise no question. `Consequences` names them when the story moves, so none is forgotten.
    public internal(set) var unread: [TimeExpression] = []
    /// In memoir and nonfiction every date is real.
    public internal(set) var isFactual = false
    /// How many sections had to be read this time. The others had not changed.
    public internal(set) var sectionsRead = 0
    /// Languages there are no rules for. Nothing was looked for in them.
    public internal(set) var unknownLanguages: Set<LanguageTag> = []

    struct Known: Sendable {
        var section: ProjectSection
        var world: WorldID
        var language: LanguageTag
        var names: [BlockID: [Named]]
        /// What was read and what was not, in reading order.
        var found: [TimeExpression]
        var unknown: Set<LanguageTag>
    }

    var known: [SectionID: Known] = [:]
    var order: [SectionID] = []

    public init() {}
}

/// Finds dates, ages and distances with plain rules. No model, no network, and nothing is ever certain.
public struct TimeReader: Sendable {
    private let languages: [String: ReadyLanguage]

    public init(languages: [TimeLanguage] = [.english]) {
        self.languages = Dictionary(languages.map { ($0.code, ReadyLanguage($0)) }, uniquingKeysWith: { _, last in last })
    }

    func ready(for language: LanguageTag) -> ReadyLanguage? {
        languages[language.description.lowercased().split { $0 == "-" || $0 == "_" }.first.map(String.init) ?? ""]
    }

    /// - Parameters:
    ///   - record: Who is in the story. Without it, ages belong to nobody and nothing about people is compared.
    ///   - previous: The last reading. Sections that have not changed since are not read again.
    public func read(_ project: Project, record: StoryRecord = StoryRecord(), previous: TimeReading? = nil) -> TimeReading {
        var names: [SectionID: [BlockID: [Named]]] = [:]
        for entity in record.entities {
            for mention in entity.mentions {
                names[mention.section, default: [:]][mention.passage.block, default: []].append(Named(
                    range: mention.passage.range, item: entity.id, isPerson: entity.kind == .person,
                    isSure: mention.judgement.certainty >= .likely && entity.isNamed
                ))
            }
        }
        var reading = TimeReading()
        reading.isFactual = ProjectForm.named(project.form).isFactual
        for id in project.outline.all {
            guard let section = project.sections[id], !Pieces.outsideTheStory.contains(section.header.role) else { continue }
            let world = project.world(of: id), language = project.language(of: id)
            let here = (names[id] ?? [:]).mapValues { $0.sorted { $0.range.lowerBound < $1.range.lowerBound } }
            var known: TimeReading.Known
            if let old = previous?.known[id], old.world == world, old.language == language, old.names == here, old.section == section {
                known = old
            } else {
                known = .init(section: section, world: world, language: language, names: here, found: [], unknown: [])
                read(section.blocks, in: language, isAside: false, into: &known)
                reading.sectionsRead += 1
            }
            reading.expressions += known.found.filter { !$0.isUnread }
            reading.unread += known.found.filter(\.isUnread)
            reading.unknownLanguages.formUnion(known.unknown)
            reading.known[id] = known
            reading.order.append(id)
        }
        return reading
    }

    private func read(_ blocks: [TextBlock], in outer: LanguageTag, isAside: Bool, into known: inout TimeReading.Known) {
        for block in blocks {
            let language = block.header.language ?? outer
            if let ready = ready(for: language) {
                var finder = Finder(
                    block: block, section: known.section.id, world: known.world, isAside: isAside, ready: ready,
                    names: known.names[block.id] ?? []
                )
                known.found += finder.read()
            } else if block.length > 0 {
                known.unknown.insert(language)
            }
            // Footnotes and captions hold paragraphs of their own.
            for inline in block.inlines {
                switch inline {
                case .footnote(let footnote): read(footnote.content, in: language, isAside: true, into: &known)
                case .picture(let picture): read(picture.caption, in: language, isAside: true, into: &known)
                case .text, .unknown: break
                }
            }
        }
    }
}
