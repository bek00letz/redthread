import AppKit

// The menus and windows are made in code, so there is no storyboard that would start the app.
// The app brings back its own windows with the writing in them, also after a crash. Without this, macOS would first
// ask whether it should try to reopen them.
UserDefaults.standard.register(defaults: ["ApplePersistenceIgnoreState": true])

let app = ProjectApplication.shared
let appDelegate = AppDelegate()
app.delegate = appDelegate
app.run()
