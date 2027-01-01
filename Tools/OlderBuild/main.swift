// What an older build of the app does with a book's file. `run.py` compiles this together with that build's own file code,
// so nothing here may use anything that came later. It is a program for tests and never opens the app or its data.
//
//   OlderBuild knows                         the newest format it knows, such as 1.2
//   OlderBuild look <book>                   says how it opens
//   OlderBuild resave <book>                 opens and saves, with nothing changed
//   OlderBuild write <book> <words> <days>   writes at the start of the first chapter and saves, over that many days
//   OlderBuild version <book> <name>         keeps a version
//   OlderBuild back <book> <name>            goes back to that version
//   OlderBuild copy <book> <to>              saves a copy
//   OlderBuild free <book> <file>            takes a picture out of every version
//   OlderBuild record <book> <journal> <words>   writes, and is gone before it saves
//   OlderBuild recover <book> <journal>      what it brings back from a journal, and saves that
//   OlderBuild read <book> <folder>          who and what it finds in the text, and what it would ask the author

import Foundation
import ProjectFile
import ProjectModel
import ProjectSession
import StoryReading

func say(_ words: String) { FileHandle.standardOutput.write(Data((words + "\n").utf8)) }

let arguments = Array(CommandLine.arguments.dropFirst())
let start = Date(timeIntervalSince1970: 1_900_000_000)

func options(day: Double) -> SaveOptions {
    var options = SaveOptions(pictureNeeds: { PictureNeeds() })
    options.now = start + day * 24 * 60 * 60
    return options
}

func write(_ words: String, in project: inout Project, _ ids: inout IdentityMaker) throws {
    guard let first = project.outline.all.first(where: { project.sections[$0] != nil }) else { throw CocoaError(.featureUnsupported) }
    try project.type(words + " ", replacing: 0..<0, in: first, ids: &ids)
}

/// Reads with that build's own rules and no model. Everything is said in words, so two books can be compared.
@MainActor func read(_ book: URL, in folder: URL) async throws {
    let opened = try OpenedProject.open(book, folders: WorkFolders(root: folder, fileExtension: "project"))
    let reader = BookReader(ProjectSession(opened), model: nil)
    var looks = 0
    while !(reader.reading != nil && reader.isCurrent) {
        looks += 1
        if looks > 6000 { throw CocoaError(.userCancelled) }
        try await Task.sleep(for: .milliseconds(10))
    }
    guard let reading = reader.reading else { return }
    func name(_ id: ItemID) -> String { reading.entity(id)?.label ?? "nobody" }
    for id in reading.order { say("found \(name(id)), \(reading.facts(about: id).count) facts") }
    for question in reader.questions {
        let kind = String(describing: question.subject).prefix { $0 != "(" }
        say("asks \(kind) about \(question.about.map(name).joined(separator: " and ")): \(question.passages.map(\.quote.string).joined(separator: " / "))")
    }
    say("lost \(reading.lostAnswers.count)")
}

func run() async throws {
    if arguments == ["knows"] { return say("\(FormatVersion.current.major).\(FormatVersion.current.minor)") }
    guard arguments.count >= 2 else { throw CocoaError(.featureUnsupported) }
    func url(_ index: Int) -> URL { URL(filePath: arguments[index], directoryHint: .isDirectory) }
    var ids = IdentityMaker(), book = try ProjectPackage.open(url(1))
    switch arguments[0] {
    case "look":
        say(book.access == .editable ? "editable" : "\(book.access)")
        for notice in book.notices { say("\(notice.kind) \(notice.path)") }
        for problem in book.project.problems() { say(problem) }
        for notice in book.versions().notices { say("version \(notice.kind) \(notice.path)") }
        for version in book.versions().versions {
            for notice in book.project(in: version).notices where notice.kind == .damaged { say("in version \(notice.path)") }
        }
    case "resave": try book.save(options: options(day: 0))
    case "write":
        for day in stride(from: 0, through: Double(arguments[3]) ?? 0, by: 6) {
            try write(day == 0 ? arguments[2] : "More.", in: &book.project, &ids)
            try book.save(options: options(day: day))
        }
    case "version":
        book.keepVersion(named: ExactString(arguments[2]), at: start, ids: &ids)
        try book.save(options: options(day: 0))
    case "back":
        guard let version = book.versions().versions.first(where: { $0.name.string == arguments[2] }) else { throw CocoaError(.fileNoSuchFile) }
        book.project.goBack(to: book.project(in: version).project, asIn: version)
        try book.save(options: options(day: 0))
    case "copy": try book.save(to: url(2))
    case "free":
        guard let name = AssetName(arguments[2]) else { throw CocoaError(.featureUnsupported) }
        book.removePictures([name])
        do {
            try book.save(options: options(day: 0))
            say("gone")
        } catch let doubt as PictureDoubt { say("\(doubt)") }
    case "record":
        var journal = try RecoveryJournal(folder: url(2))
        try journal.reset(to: book)
        try write(arguments[3], in: &book.project, &ids)
        try journal.record(book)
    case "recover":
        switch try RecoveryJournal(folder: url(2)).recover(for: book) {
        case .nothing: say("nothing")
        case .unsavedChanges(var recovered):
            say("unsaved changes")
            try recovered.save(options: options(day: 0))
        case .separateCopy(var copy):
            say("separate copy")
            try copy.save(to: url(2).appending(path: "copy", directoryHint: .isDirectory))
        }
    case "read": try await read(url(1), in: url(2))
    default: throw CocoaError(.featureUnsupported)
    }
}

do {
    try await run()
} catch {
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(2)
}
