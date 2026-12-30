import EngineHosting
import Foundation

let host = EngineServiceHost()
let listener = NSXPCListener.service()
listener.delegate = host
listener.resume()  // Never returns.
