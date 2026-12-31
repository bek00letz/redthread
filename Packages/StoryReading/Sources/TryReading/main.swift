import Foundation

// Run by hand, and by the workflow. Only invented text and old novels, and nothing leaves the Mac.
switch CommandLine.arguments.dropFirst().first {
case "measure": try await Measure.run()
case "apple": try await AppleTrial.run()
case "people" where CommandLine.arguments.count == 3: try await People.run(CommandLine.arguments[2])
case "people" where CommandLine.arguments.count == 4: try await People.run(CommandLine.arguments[2], model: CommandLine.arguments[3])
default: print("Use “measure” for how long a book of 150,000 words takes, or “apple” to try Apple’s model on a short story. “people” is for the two programs in Tools/WhoIsWho.")
}
