import AppKit
import ProjectSession

extension Explanation {
    /// Says it on a window, as a sheet.
    func show(on window: NSWindow) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = advice
        alert.beginSheetModal(for: window)
    }
}
