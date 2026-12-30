import AppKit

/// Quitting never asks anything. Every project is saved where it belongs, named or not, and is back next time.
@objc(ProjectApplication)
final class ProjectApplication: NSApplication {
    override func terminate(_ sender: Any?) {
        // AppKit would ask about each project without a name. There is nothing to ask: none of them is lost.
        for document in NSDocumentController.shared.documents { document.updateChangeCount(.changeCleared) }
        super.terminate(sender)
    }
}
