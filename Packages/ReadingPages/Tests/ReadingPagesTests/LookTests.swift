import AppKit
import PrintedPages
import Testing
@testable import ReadingPages

/// Draws what is seen into files, for whoever wants to look. Only when a folder is named.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["READING_PICTURES"] != nil))
struct LookTests {
    private func save(_ reader: Reader, _ name: String) throws {
        let view = reader.page.view
        view.layoutSubtreeIfNeeded()
        let map = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * 2), pixelsHigh: Int(view.bounds.height * 2), bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )!
        map.size = view.bounds.size
        view.cacheDisplay(in: view.bounds, to: map)
        let folder = URL(filePath: ProcessInfo.processInfo.environment["READING_PICTURES"]!)
        try map.representation(using: .png, properties: [:])!.write(to: folder.appending(path: "\(name).png"))
    }

    @Test(arguments: [false, true]) func pagesAreSeen(isDark: Bool) async throws {
        let reader = try Reader(dark: isDark) { try Invented.fill(&$0, &$1, chapters: 6, words: 2500) }, end = isDark ? "-dark" : ""
        let id = reader.sections[1], block = reader.project.sections[id]!.scenes[1].blocks[2]
        reader.caret = .init(section: id, caret: .init(block: block.id, offset: 20))
        await reader.come()
        try? await Task.sleep(for: .milliseconds(300))
        try save(reader, "pages\(end)")
        reader.page.showWhole(true)
        reader.page.whole.layout()
        try? await Task.sleep(for: .milliseconds(700))
        try save(reader, "whole\(end)")
        reader.page.showWhole(false)
        reader.resize(CGSize(width: 380, height: 640))
        try? await Task.sleep(for: .milliseconds(300))
        try save(reader, "narrow\(end)")
    }
}
