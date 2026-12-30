import AppKit

// The menus and windows are made in code, so there is no storyboard that would start the app.
let app = ProjectApplication.shared
let appDelegate = AppDelegate()
app.delegate = appDelegate
app.run()
