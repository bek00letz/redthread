import ProjectModel

extension ProjectPackage {
    /// Adds up something about the sections of many versions, such as their words. A chapter that versions
    /// share is read once. A version with a part that cannot be read has no total.
    public func totals(
        in versions: [ProjectVersion], zones: Set<OutlineZone>, of measure: (ProjectSection) -> Int
    ) -> [VersionID: Int] {
        var known: [String: Int?] = [:]
        func total(_ mark: String, _ path: String) -> Int? {
            if let total = known[mark] { return total }
            let section = try? ProjectSection(json: JSON(data: stored(ProjectVersion.storedCopy(mark))), place: path)
            let total = section.map(measure)
            known[mark] = .some(total)
            return total
        }
        var totals: [VersionID: Int] = [:]
        for version in versions {
            guard let mark = version.parts[PartPath.project],
                  let part = try? JSON(data: stored(ProjectVersion.storedCopy(mark))), case .object(let fields) = part,
                  let outline = try? fields["outline"].map({ try Outline(json: $0, place: "project.outline") }) ?? Outline()
            else { continue }
            var sum = 0, isWhole = true
            for id in OutlineZone.allCases.filter(zones.contains).flatMap({ outline[$0].flatMap(\.all) }) {
                let path = PartPath.section(id)
                // Without a stored copy the chapter was already unreadable when the version was made.
                guard let mark = version.parts[path] else { continue }
                if let total = total(mark, path) { sum += total } else { isWhole = false }
            }
            if isWhole { totals[version.id] = sum }
        }
        return totals
    }
}
