import ProjectModel

extension ProjectPackage {
    /// How long the book was in each version, counted as `Project.wordCount` does. A chapter that versions share is
    /// read once. A version with a part that cannot be read has no count.
    public func wordCounts(in versions: [ProjectVersion]) -> [VersionID: Int] {
        var known: [String: Int?] = [:]
        func words(_ mark: String, _ path: String) -> Int? {
            if let words = known[mark] { return words }
            let section = try? ProjectSection(json: JSON(data: stored(ProjectVersion.storedCopy(mark))), place: path)
            let words = section?.wordCount
            known[mark] = .some(words)
            return words
        }
        var counts: [VersionID: Int] = [:]
        for version in versions {
            guard let mark = version.parts[PartPath.project],
                  let part = try? JSON(data: stored(ProjectVersion.storedCopy(mark))), case .object(let fields) = part,
                  let outline = try? fields["outline"].map({ try Outline(json: $0, place: "project.outline") }) ?? Outline()
            else { continue }
            var sum = 0, isWhole = true
            for id in outline.counted {
                let path = PartPath.section(id)
                // Without a stored copy the chapter was already unreadable when the version was made.
                guard let mark = version.parts[path] else { continue }
                if let words = words(mark, path) { sum += words } else { isWhole = false }
            }
            if isWhole { counts[version.id] = sum }
        }
        return counts
    }
}
