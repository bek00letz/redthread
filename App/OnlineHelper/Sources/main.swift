import Foundation
import OnlineHelper
import XPC

// The only part of the app with the network. macOS starts it when the app calls, and no other app can call it.
let helper = Helper(NetworkTransport(), FileNotebook())
let listener = try XPCListener(service: Bundle.main.bundleIdentifier ?? "") { HelperListener.answer($0, with: helper) }
withExtendedLifetime(listener) { dispatchMain() }
