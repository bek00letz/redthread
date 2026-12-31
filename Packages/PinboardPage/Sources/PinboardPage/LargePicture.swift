import AppKit
import ProjectFile
import ProjectModel
import Quartz

/// A picture or a PDF from the pinboard in the Mac's own quick look, whole and large. That one opens files, so this keeps a
/// copy for as long as it is open. It can be shared and opened elsewhere from there, so a picture leaves its hidden details
/// behind.
@MainActor
final class LargePicture: NSObject, @preconcurrency QLPreviewPanelDataSource, @preconcurrency QLPreviewPanelDelegate {
    private final class Item: NSObject, QLPreviewItem {
        let previewItemURL: URL!
        let previewItemTitle: String!
        init(_ url: URL, _ title: String) { (previewItemURL, previewItemTitle) = (url, title) }
    }

    private var item: Item?
    private var from: () -> NSRect = { .zero }
    var hasSomething: Bool { item != nil }

    /// - Parameter from: where it grows from and goes back to, on the screen.
    func show(_ data: Data, named title: String, _ asset: AssetName, from: @escaping () -> NSRect) {
        letGo()
        let folder = FileManager.default.temporaryDirectory.appending(path: "Large-\(UUID().uuidString)", directoryHint: .isDirectory)
        guard let (data, type) = Self.shared(data, asset) else { return NSSound.beep() }
        let file = folder.appending(path: "\(asset.fingerprint).\(type)")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: file)
        } catch { return NSSound.beep() }
        item = Item(file, title)
        self.from = from
        guard let panel = QLPreviewPanel.shared() else { return }
        if panel.isVisible { panel.reloadData() } else { panel.makeKeyAndOrderFront(nil) }
    }

    /// What goes into that copy.
    static func shared(_ data: Data, _ asset: AssetName) -> (data: Data, type: String)? {
        asset.fileExtension == "pdf" ? (data, "pdf") : OutgoingPicture(data).map { ($0.data, $0.type) }
    }

    func begin(_ panel: QLPreviewPanel) {
        panel.dataSource = self
        panel.delegate = self
    }

    func end(_ panel: QLPreviewPanel) { letGo() }

    private func letGo() {
        if let folder = item?.previewItemURL.deletingLastPathComponent() { try? FileManager.default.removeItem(at: folder) }
        item = nil
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { item == nil ? 0 : 1 }
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! { item }
    func previewPanel(_ panel: QLPreviewPanel!, sourceFrameOnScreenFor item: (any QLPreviewItem)!) -> NSRect { from() }
}
