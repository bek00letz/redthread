// Gives a test machine the largest desktop it offers, so a wide window has room. Never needed on a person's Mac.
import CoreGraphics

let display = CGMainDisplayID()
let modes = (CGDisplayCopyAllDisplayModes(display, nil) as? [CGDisplayMode] ?? []).filter { $0.isUsableForDesktopGUI() }
let wanted = modes.filter { $0.width <= 2560 }.max { ($0.width, $0.height) < ($1.width, $1.height) }
if let wanted { CGDisplaySetDisplayMode(display, wanted, nil) }
print("Desktop: \(CGDisplayPixelsWide(display)) by \(CGDisplayPixelsHigh(display)), out of \(modes.map { "\($0.width)x\($0.height)" })")
