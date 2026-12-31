import Foundation
import ProjectModel
@testable import PrintedPages

extension PrintedPages {
    /// For books without pictures.
    init(_ project: Project, design: PageDesign) throws { try self.init(project, design: design) { _ in throw CocoaError(.fileNoSuchFile) } }

    /// The first page with text in it.
    var first: PrintedPage { pages.first { $0.kind == .opening }! }

    /// What a page says, line by line, as somebody would copy it out.
    func lines(_ page: PrintedPage) -> [String] {
        page.lines.map { texts[$0.text].words($0.range) + ($0.endsInHyphen ? "-" : "") }
    }

    func edges(_ line: SetLine) -> (start: Double, end: Double) {
        let fonts = Fonts(design), made = fonts.line(fonts.attributed(texts[line.text]), line)
        return (line.x, line.x + Fonts.width(made))
    }
}
