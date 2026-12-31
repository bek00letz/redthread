import Foundation
import ProjectModel
import ProjectSession
import WordFiles

/// What is remembered about the Word file a project was made from. It stays beside the project, on this Mac, among
/// the app's own files: the project's file has no place for it, and the words in the report exist nowhere else.
public struct Arrival: Hashable, Sendable {
    /// The name of the Word file.
    public let file: String
    public let date: Date
    public let report: WordReport
    /// Nil if they can't be read any more. The report still can.
    public let findings: Findings?
    /// The author put the bar above the page away. The rest stays.
    public var isPutAway = false

    private struct Label: Codable {
        var file: String
        var date: Date
        var report: WordReport
    }

    private static let reportName = "report.json", findingsName = "findings.json", putAwayName = "put-away"

    init(file: String, date: Date, report: WordReport, findings: Findings?) {
        self.file = file
        self.date = date
        self.report = report
        self.findings = findings
    }

    /// The report is a file of its own, so nothing that goes wrong with the rest can cost its words.
    func write(to folders: WorkFolders, for project: ProjectID) throws {
        let folder = folders.arrival(project)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(Label(file: file, date: date, report: report)).write(to: folder.appending(path: Self.reportName), options: .atomic)
        if let findings { try JSONEncoder().encode(findings).write(to: folder.appending(path: Self.findingsName), options: .atomic) }
    }

    /// Nil for a project that came from nowhere, or from a Word file opened on another Mac.
    public static func of(_ project: ProjectID, in folders: WorkFolders) -> Arrival? {
        let folder = folders.arrival(project)
        guard let data = try? Data(contentsOf: folder.appending(path: reportName)),
              let label = try? JSONDecoder().decode(Label.self, from: data) else { return nil }
        let findings = (try? Data(contentsOf: folder.appending(path: findingsName))).flatMap { try? JSONDecoder().decode(Findings.self, from: $0) }
        var arrival = Arrival(file: label.file, date: label.date, report: label.report, findings: findings)
        arrival.isPutAway = FileManager.default.fileExists(atPath: folder.appending(path: putAwayName).path)
        return arrival
    }

    /// Whether there is one, without reading it.
    public static func exists(for project: ProjectID, in folders: WorkFolders) -> Bool {
        FileManager.default.fileExists(atPath: folders.arrival(project).appending(path: reportName).path)
    }

    public static func putAway(_ project: ProjectID, in folders: WorkFolders) {
        try? Data().write(to: folders.arrival(project).appending(path: putAwayName))
    }

    static func forget(_ project: ProjectID, in folders: WorkFolders) {
        try? FileManager.default.removeItem(at: folders.arrival(project))
    }
}
