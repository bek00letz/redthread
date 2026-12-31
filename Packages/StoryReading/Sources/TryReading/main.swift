import Foundation

// Run by hand, and by the workflow. Only invented text, and nothing leaves the Mac.
switch CommandLine.arguments.dropFirst().first {
case "measure": try await Measure.run()
case "apple": try await AppleTrial.run()
default: print("Use “measure” for how long a book of 150,000 words takes, or “apple” to try Apple’s model on a short story.")
}
