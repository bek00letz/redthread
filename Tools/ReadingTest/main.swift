// Measures how well Apple's on-device model finds people and places, and
// whether it knows who is who, on the hand-marked passages in Engine/Fixtures/names.
//
// It reads the way the app would: a few paragraphs at a time, carrying only a
// short list of who has appeared so far. The model names things; plain code
// finds every position, so a position can never be made up.
//
//   reading-test --check               is the model ready?
//   reading-test --selftest            is the scoring right? needs no model
//   reading-test <marked file> ...     read and score, passages side by side
//   add --detail to see what became of every marked name
import Foundation
import FoundationModels

@Generable enum Kind: String { case person, place }

@Generable struct Found {
    @Guide(description: "The name exactly as written in the passage, without a possessive ending")
    var written: String
    var kind: Kind
    @Guide(description: "The fullest name known for this person or place. Reuse the name from the known list when it is the same one.")
    var identity: String
}

@Generable struct Reading {
    @Guide(description: "Every different written form of a proper name of a person or a place in the passage")
    var names: [Found]
}

struct Mark { let kind: Kind; let id: String; let range: NSRange }
struct Guess { let kind: Kind; let identity: String; let range: NSRange }

func parse(_ marked: String) -> (String, [Mark]) {
    let pattern = try! NSRegularExpression(pattern: #"\{([pl]):([^|}]+)\|([^}]+)\}"#)
    let source = marked as NSString
    var plain = "", marks: [Mark] = [], last = 0
    for m in pattern.matches(in: marked, range: NSRange(location: 0, length: source.length)) {
        plain += source.substring(with: NSRange(location: last, length: m.range.location - last))
        let text = source.substring(with: m.range(at: 3))
        marks.append(Mark(kind: source.substring(with: m.range(at: 1)) == "p" ? .person : .place,
                          id: source.substring(with: m.range(at: 2)),
                          range: NSRange(location: (plain as NSString).length, length: (text as NSString).length)))
        plain += text
        last = m.range.location + m.range.length
    }
    return (plain + source.substring(from: last), marks)
}

/// Whole paragraphs, grouped up to about `limit` words, with their position.
func pieces(_ text: String, limit: Int = 260) -> [NSRange] {
    let ns = text as NSString
    var out: [NSRange] = [], start = 0, words = 0, at = 0
    while at < ns.length {
        let p = ns.paragraphRange(for: NSRange(location: at, length: 0))
        let count = ns.substring(with: p).split(whereSeparator: \.isWhitespace).count
        if words > 0, words + count > limit { out.append(NSRange(location: start, length: at - start)); start = at; words = 0 }
        words += count
        at = p.location + p.length
    }
    if start < ns.length { out.append(NSRange(location: start, length: ns.length - start)) }
    return out
}

func occurrences(of name: String, in text: NSString, within piece: NSRange) -> [NSRange] {
    let escaped = NSRegularExpression.escapedPattern(for: name)
    guard let r = try? NSRegularExpression(pattern: "(?<![\\p{L}\\p{M}\\p{N}])\(escaped)(?![\\p{L}\\p{M}\\p{N}])") else { return [] }
    return r.matches(in: text as String, range: piece).map(\.range)
}

struct Score { var marked = 0, found = 0, right = 0, wrongKind = 0, extra = 0 }

func score(_ kind: Kind, _ marks: [Mark], _ guesses: [Guess]) -> Score {
    var s = Score()
    // Pair each marked person with one identity the model used, strongest pairs first.
    // Mixing two people up, or splitting one in two, then counts as an error.
    var votes: [String: [String: Int]] = [:]
    func best(_ m: Mark) -> Guess? {
        guesses.filter { NSIntersectionRange($0.range, m.range).length > 0 }
            .max { NSIntersectionRange($0.range, m.range).length < NSIntersectionRange($1.range, m.range).length }
    }
    let mine = marks.filter { $0.kind == kind }
    for m in mine { if let g = best(m), g.kind == kind { votes[g.identity, default: [:]][m.id, default: 0] += 1 } }
    let pairs = votes.flatMap { identity, ids in ids.map { (identity: identity, id: $0.key, n: $0.value) } }
        .sorted { ($1.n, $0.identity, $0.id) < ($0.n, $1.identity, $1.id) }
    var idFor: [String: String] = [:], taken: Set<String> = []
    for pair in pairs where idFor[pair.identity] == nil && !taken.contains(pair.id) { idFor[pair.identity] = pair.id; taken.insert(pair.id) }
    for m in mine {
        s.marked += 1
        guard let g = best(m) else { continue }
        guard g.kind == kind else { s.wrongKind += 1; continue }
        s.found += 1
        if idFor[g.identity] == m.id { s.right += 1 }
    }
    s.extra = guesses.filter { g in g.kind == kind && !marks.contains { NSIntersectionRange($0.range, g.range).length > 0 } }.count
    return s
}

func selfTest() -> Bool {
    let (text, marks) = parse("{p:a|Ann Lee} met {p:b|Bo Lee} in {l:x|Oslo}. {p:a|Ann} left {l:x|Oslo}.")
    func g(_ kind: Kind, _ who: String, _ m: Mark) -> Guess { Guess(kind: kind, identity: who, range: m.range) }
    let perfect = marks.map { g($0.kind, $0.id, $0) }
    // Ann's second mention filed under Bo; then Ann split in two; then nothing found.
    let confused = [g(.person, "A", marks[0]), g(.person, "B", marks[1]), g(.place, "x", marks[2]), g(.person, "B", marks[3]), g(.place, "x", marks[4])]
    let split = [g(.person, "A", marks[0]), g(.person, "B", marks[1]), g(.person, "Ann", marks[3])]
    let ok = text == "Ann Lee met Bo Lee in Oslo. Ann left Oslo."
        && score(.person, marks, perfect).right == 3 && score(.place, marks, perfect).right == 2
        && score(.person, marks, confused).found == 3 && score(.person, marks, confused).right == 2
        && score(.person, marks, split).right == 2 && score(.person, marks, []).found == 0
        && occurrences(of: "Ann", in: "Anna, Ann's" as NSString, within: NSRange(location: 0, length: 11)).count == 1
    print(ok ? "Scoring works." : "Scoring is wrong."); return ok
}
if CommandLine.arguments.dropFirst().first == "--selftest" { exit(selfTest() ? 0 : 1) }

let model = SystemLanguageModel(useCase: .general, guardrails: .permissiveContentTransformations)

func read(_ path: String) async throws -> String {
    let (text, marks) = parse(try String(contentsOfFile: path, encoding: .utf8).precomposedStringWithCanonicalMapping)
    let ns = text as NSString
    var known: [String: Kind] = [:], guesses: [Guess] = [], invented: [String] = [], failures: [String] = [], times: [Double] = []
    let all = pieces(text)
    for (i, piece) in all.enumerated() {
        let session = LanguageModelSession(model: model, instructions: """
            You read fiction and list the proper names of people and places in it. \
            A person may be written several ways, including nicknames, titles, a surname alone or another alphabet: give them all the same identity. \
            People who share a surname are different people. \
            Do not list titles without a name, nationalities, ships, months or pronouns. Do not guess names that are not written.
            """)
        let list = known.sorted { $0.key < $1.key }.map { "\($0.key) (\($0.value.rawValue))" }.joined(separator: "; ")
        let start = ContinuousClock.now
        do {
            let answer = try await session.respond(
                to: "Known so far: \(list.isEmpty ? "nobody yet" : list)\n\nPassage:\n\(ns.substring(with: piece))",
                generating: Reading.self, options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 1200)).content
            // Longest forms first, so "Ann" never claims part of "Ann Lee".
            for f in answer.names.sorted(by: { $0.written.count > $1.written.count }) {
                let written = f.written.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
                guard !written.isEmpty else { continue }
                let spots = occurrences(of: written, in: ns, within: piece)
                if spots.isEmpty { invented.append(written); continue }
                known[f.identity] = f.kind
                for r in spots where !guesses.contains(where: { NSIntersectionRange($0.range, r).length > 0 }) {
                    guesses.append(Guess(kind: f.kind, identity: f.identity, range: r))
                }
            }
        } catch { failures.append("piece \(i + 1): \(String(describing: error).prefix(160))") }
        let d = (ContinuousClock.now - start).components
        times.append(Double(d.seconds) + Double(d.attoseconds) / 1e18)
    }
    let missed = marks.map { m -> String in
        let g = guesses.first { NSIntersectionRange($0.range, m.range).length > 0 }
        return "\(ns.substring(with: m.range)) [\(m.id)] -> \(g?.identity ?? "MISSED")"
    }
    let detail = CommandLine.arguments.contains("--detail") ? "\n  " + Dictionary(grouping: missed, by: { $0 }).map { "\($0.value.count)x \($0.key)" }.sorted().joined(separator: "\n  ") : ""
    let p = score(.person, marks, guesses), l = score(.place, marks, guesses)
    func line(_ n: String, _ s: Score) -> String { "  \(n): \(s.marked) marked, \(s.found) found, \(s.right) right one, \(s.wrongKind) wrong kind, \(s.extra) extra" }
    return """
        \(URL(fileURLWithPath: path).lastPathComponent)
        \(line("people", p))
        \(line("places", l))
          pieces: \(all.count), failed: \(failures.count), seconds each: \(times.map { String(format: "%.1f", $0) }.joined(separator: " "))
          not in the text: \(invented.isEmpty ? "none" : invented.joined(separator: ", "))
          identities: \(known.keys.sorted().joined(separator: "; "))
        \(failures.map { "  FAILED \($0)" }.joined(separator: "\n"))\(detail)
        """
}

let arguments = Array(CommandLine.arguments.dropFirst())
switch model.availability {
case .available: print("Model ready. Room for \(model.contextSize) tokens.")
case .unavailable(let why): print("Model not available: \(why)"); exit(2)
}
if arguments.first == "--check" {
    for code in ["en", "ro", "uk", "ru", "fr"] { print("  \(code): \(model.supportsLocale(Locale(identifier: code)) ? "supported" : "not supported")") }
    exit(0)
}
await withTaskGroup(of: String.self) { group in
    for path in arguments where path != "--detail" { group.addTask { do { return try await read(path) } catch { return "\(path): \(error)" } } }
    for await report in group { print(report) }
}
