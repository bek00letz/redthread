import Foundation
import ProjectModel

/// Lays out pages and writes PDFs, one after the other, on a thread of its own.
///
/// Asking for a font can wait for another program of macOS. Where that happens on all threads that Swift shares between
/// tasks, none is left to go on, and everything stands still. So this is the only way to get pages from outside.
/// Both stop when the task that asked is cancelled.
public actor PageMaker {
    public static let shared = PageMaker()
    private let queue = DispatchSerialQueue(label: "PrintedPages", qos: .userInitiated)
    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private init() {}

    public func pages(of project: Project, design: PageDesign, pictures: @escaping PictureReader) throws -> PrintedPages {
        try PrintedPages(project, design: design, pictures: pictures)
    }

    /// The file is there only when it is complete, and one that was there before stays until then.
    public func write(_ pages: PrintedPages, to url: URL) throws { try pages.writePDF(to: url) }
}
