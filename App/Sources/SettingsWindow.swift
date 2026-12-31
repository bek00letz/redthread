import AppKit
import ProjectEditor
import SwiftUI
import WordOpening

/// The app's settings. As few as possible.
final class SettingsWindowController: NSWindowController {
    init() {
        let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
        window.styleMask = [.titled, .closable]
        window.title = "Settings"
        window.isRestorable = false
        super.init(window: window)
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func cancelOperation(_ sender: Any?) { close() }
}

struct SettingsView: View {
    @AppStorage(WordOpener.choiceKey) private var choice = OpeningChoice.ask

    var body: some View {
        Form {
            Picker("When opening a Word or Pages document:", selection: $choice) {
                ForEach(OpeningChoice.allCases, id: \.self) { Text($0.name).tag($0) }
            }
            .pickerStyle(.radioGroup)
            Text("If blank lines could mean something in a file, you are always asked about them.")
                .font(.callout)
                .foregroundStyle(Color(nsColor: RowLook.quiet))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(24)
        .frame(width: 480)
    }
}
