import Foundation
import PracticeBook
import ProjectModel
import ProjectSession
import StoryReading

/// How long a book of 150,000 invented words takes, what it needs in memory, and how long it ever holds the main thread.
@MainActor enum Measure {
    static func run() async throws {
        let book = try PracticeBook.project(chapters: 40, wordsPerChapter: 3_750)
        let words = book.sections.values.reduce(0) { $0 + $1.blocks.reduce(0) { $0 + $1.plainText.split(separator: " ").count } }
        var rows: [(String, String)] = [("Words", words.formatted())]
        func note(_ name: String, _ value: Double, _ unit: String) { rows.append((name, "\(value.formatted(.number.precision(.fractionLength(value < 10 ? 2 : 0)))) \(unit)")) }
        var pace = ReadingPace()
        pace.pause = .milliseconds(200)

        // Typing alone, to know what the rest of the app costs.
        let quiet = Desk(), session = try quiet.open(book)
        let alone = try await longestTurn { try await type(in: session, nil, for: .seconds(3)) }
        note("Longest turn of the main thread, typing with no reading", alone.clock, "ms")
        await session.close()

        let desk = Desk(), open = try desk.open(book), before = footprint(), clock = ContinuousClock.now
        let plain = BookReader(open, model: nil, conditions: AnyMoment(), pace: pace)
        try await wait { plain.isCurrent }
        note("First reading without a model, names by plain rules", clock.duration(to: .now).inMilliseconds / 1000, "s")
        let found = plain.reading!.record.entities.count
        rows.append(("People and places it finds", found.formatted()))
        let bare = try await longestTurn { try await type(in: open, plain, for: .seconds(8)) }
        note("Longest turn of the main thread, typing without a model", bare.clock, "ms")
        await open.close()

        // The model knows every name and answers at once, so this is what the plain code costs.
        let suggester = PracticeSuggester(), again = try desk.open(book), start = ContinuousClock.now
        let model = ReadingModel(names: suggester, phrases: PracticeSorter(suggester))
        let reader = BookReader(again, model: model, conditions: AnyMoment(), pace: pace)
        let hold = try await longestTurn {
            try await wait { reader.reading?.isComplete == true }
            note("First reading with a model that takes no time", start.duration(to: .now).inMilliseconds / 1000, "s")
            try await type(in: again, reader, for: .seconds(12))
        }
        note("Longest turn of the main thread, typing while it reads", hold.clock, "ms")
        note("The same without what other programs took", hold.work, "ms")
        try await wait { reader.isCurrent && reader.reading!.isComplete }
        note("Memory the reading takes", Double(footprint() - before) / 1_048_576, "MB")

        let reading = reader.reading!, passages = reading.record.entities.flatMap { $0.mentions.map(\.passage) }
        try type("x", in: again)
        let following = ContinuousClock.now
        for passage in passages { _ = reader.place(of: passage) }
        note("Following \(passages.count.formatted()) passages", following.duration(to: .now).inMilliseconds, "ms")

        let closing = ContinuousClock.now
        await again.close()
        note("Closing while it reads", closing.duration(to: .now).inMilliseconds, "ms")
        let file = try FileManager.default.attributesOfItem(atPath: desk.folders.reading(book.id).path)[.size] as! Int
        note("The file on this Mac", Double(file) / 1024, "KB")

        let third = try desk.open(book), opened = ContinuousClock.now
        let last = BookReader(third, model: model, conditions: AnyMoment())
        try await wait { last.isCurrent }
        note("Opening it again", opened.duration(to: .now).inMilliseconds / 1000, "s")
        let scene = ContinuousClock.now
        try type("Mara Voss had red hair. ", in: third)
        try await wait { last.isCurrent && last.reading!.isComplete }
        note("From the last key to the new result, with all pauses", scene.duration(to: .now).inMilliseconds / 1000, "s")
        await third.close()

        var lines = ["| What | Measured |", "|---|--:|"] + rows.map { "| \($0.0) | \($0.1) |" }
        lines.append("")
        print(lines.joined(separator: "\n"))
        if let path = ProcessInfo.processInfo.environment["READING_NUMBERS"] {
            try lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
        }
    }

    private static func type(_ text: String, in session: ProjectSession) throws {
        let id = session.project.outline.all[20]
        try session.change("Typing") { project, ids in
            try project.type(text, replacing: 0..<0, in: id, ids: &ids)
            return nil
        }
    }

    /// Types with short rests, and asks where sixty passages are after every key, as a screen would.
    private static func type(in session: ProjectSession, _ reader: BookReader?, for time: Duration) async throws {
        let end = ContinuousClock.now + time
        var count = 0
        while ContinuousClock.now < end {
            try type("a", in: session)
            count += 1
            if let reader, let reading = reader.reading {
                for entity in reading.record.entities.prefix(60) {
                    if let mention = entity.mentions.first { _ = reader.place(of: mention.passage) }
                }
            }
            // Every now and then long enough for a reading to begin, and to be stopped or shown.
            try await Task.sleep(for: count.isMultiple(of: 12) ? .milliseconds(Int.random(in: 300...2_500)) : .milliseconds(60))
        }
    }

    /// The longest turn of the main thread, from waking up to going back to sleep, in milliseconds. By the clock it also
    /// counts what other programs took away meanwhile, so the time it really worked is beside it.
    private static func longestTurn(during body: () async throws -> Void) async throws -> (clock: Double, work: Double) {
        var began = ContinuousClock.now, workBegan = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        var longest = Duration.zero, most: UInt64 = 0
        let activities = CFRunLoopActivity.afterWaiting.rawValue | CFRunLoopActivity.beforeWaiting.rawValue
        let observer = CFRunLoopObserverCreateWithHandler(nil, activities, true, 0) { _, activity in
            if activity == .afterWaiting {
                (began, workBegan) = (.now, clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID))
            } else {
                longest = max(longest, began.duration(to: .now))
                most = max(most, clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - workBegan)
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        try await Task.sleep(for: .milliseconds(5))
        (longest, most) = (.zero, 0)
        try await body()
        CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes)
        return (longest.inMilliseconds, Double(most) / 1_000_000)
    }

    /// What macOS counts as this process's own memory.
    private static func footprint() -> Int {
        var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint) : 0
    }
}
