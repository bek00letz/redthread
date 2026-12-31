import Foundation
import ProjectModel
import ProjectSession
import StoryReading

/// How far the reading is, and what is missing, in words. Never a warning: what the rules find is there either way.
public struct ReadingWords: Hashable, Sendable {
    public enum Button: Hashable, Sendable { case pause, goOn }
    /// Whose job the names are. Only about the Mac's own model is there something to say here: what stops another one stands
    /// where it was chosen, and nothing is missing for whoever wants none.
    public enum NamesBy: Hashable, Sendable { case theMac, another, nobody }

    /// Below the heading while the book is read for the first time. Empty when there is nothing to say.
    public private(set) var line = ""
    public private(set) var button: Button?
    /// Below the list or in its place: why nobody is there, or why somebody may be missing.
    public private(set) var remarks: [String] = []

    /// - Parameters:
    ///   - language: what a language is called.
    public init(_ reading: BookReading?, _ progress: ReadingProgress?, isPaused: Bool, namesBy: NamesBy = .theMac, language: (LanguageTag) -> String) {
        guard let reading else {
            remarks = ["Reading your book…"]
            return
        }
        if let progress {
            let usual = ProjectForm.named(reading.project.form).usualSection.role
            let chapters = "\(progress.sectionsRead.formatted()) of \(SectionNames.counted(progress.sections, usual))"
            line = switch progress.waiting {
            case nil: "Reading, \(chapters)"
            case .paused: "Paused, \(chapters)"
            case .lowPowerMode: "Waiting, Low Power Mode is on"
            case .lowBattery: "Waiting until your Mac charges"
            case .hot: "Waiting until your Mac cools down"
            }
            button = isPaused ? .goOn : .pause
        } else if isPaused, !reading.isComplete {
            line = "Paused"
            button = .goOn
        }
        if reading.record.entities.isEmpty {
            // How far it is comes only when that is worth saying. The model may be at work before.
            let isReading = progress != nil || reading.model == .ready && !reading.isComplete
            remarks = [isReading ? "No people or places so far." : "No people or places yet. They show up here as you write."]
        }
        remarks += Self.missing(in: reading, namesBy, language)
    }

    /// For a project that can only be looked at, which is not read.
    public static let onlyLooking: ReadingWords = {
        var words = ReadingWords()
        words.remarks = ["This project can only be looked at here. People and places are found in books you can write in."]
        return words
    }()

    private init() {}

    private static func missing(in reading: BookReading, _ namesBy: NamesBy, _ name: (LanguageTag) -> String) -> [String] {
        var lines: [String] = []
        let some = "A few people and places may be missing."
        if namesBy == .theMac, !reading.isComplete {
            switch reading.model {
            case .ready: break
            case .none, .notOnThisMac: lines.append("This Mac has no language model to help with reading. \(some)")
            case .switchedOff: lines.append("Apple Intelligence is switched off, so only plain rules read your book. \(some)")
            case .downloading: lines.append("macOS is still getting its language model. More may turn up when it’s there.")
            case .busy, .notAnswering: lines.append("The Mac’s language model isn’t answering just now. More may turn up later.")
            case .unknownLanguage(let tag): lines.append("The Mac’s language model doesn’t know \(name(tag)). \(some)")
            }
        }
        let unknown = reading.unknownLanguages.map(name).sorted()
        if !unknown.isEmpty { lines.append("In \(CardWords.list(unknown)), only names are found so far, and no facts.") }
        if reading.project.outline.all.contains(where: { reading.project.sections[$0] == nil }) {
            lines.append("Chapters that can’t be opened were not read.")
        }
        return lines
    }
}
