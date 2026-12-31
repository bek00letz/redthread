import AppKit
import ProjectSession

extension Explanation {
    var alert: NSAlert {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = advice
        return alert
    }

    /// Says it on a window, as a sheet.
    func show(on window: NSWindow) { alert.beginSheetModal(for: window) }

    /// Says it where there is no window it belongs to. Not from inside a task, which would hold up every other one.
    func show() { alert.runModal() }
}
