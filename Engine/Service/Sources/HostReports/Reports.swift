// What the test host prints for each scenario, as JSON.

public struct InfoReport: Codable, Sendable {
    public var engineRevision: String
    public var operations: [String]
    public var processID: Int32
    /// Asks the service for a fault, and names the error that came back.
    public var faultAnswer: String

    public init(engineRevision: String, operations: [String], processID: Int32, faultAnswer: String) {
        self.engineRevision = engineRevision
        self.operations = operations
        self.processID = processID
        self.faultAnswer = faultAnswer
    }
}

public struct AnalysisReport: Codable, Sendable {
    public var runs: [Run]

    public init(runs: [Run]) { self.runs = runs }

    public struct Run: Codable, Sendable {
        public var name: String
        public var words: Int
        /// From asking to having the checked answer in the app.
        public var seconds: Double
        /// The engine's process, after the run.
        public var footprintBytes: UInt64
        public var peakFootprintBytes: UInt64
        public var people: Int
        public var places: Int
        public var facts: Int
        public var dialogue: Int
        public var events: Int
        public var warnings: Int
        /// Places the engine pointed at, and how many matched the text.
        public var spans: Int
        public var matchingSpans: Int

        public init(
            name: String, words: Int, seconds: Double, footprintBytes: UInt64, peakFootprintBytes: UInt64, people: Int,
            places: Int, facts: Int, dialogue: Int, events: Int, warnings: Int, spans: Int, matchingSpans: Int
        ) {
            self.name = name
            self.words = words
            self.seconds = seconds
            self.footprintBytes = footprintBytes
            self.peakFootprintBytes = peakFootprintBytes
            self.people = people
            self.places = places
            self.facts = facts
            self.dialogue = dialogue
            self.events = events
            self.warnings = warnings
            self.spans = spans
            self.matchingSpans = matchingSpans
        }
    }
}

public struct RecoveryReport: Codable, Sendable {
    public var hostProcessID: Int32
    public var rounds: [Round]

    public init(hostProcessID: Int32, rounds: [Round]) {
        self.hostProcessID = hostProcessID
        self.rounds = rounds
    }

    /// One failure, and the ordinary analysis asked for straight after it.
    public struct Round: Codable, Sendable {
        public var failure: String
        public var secondsToFail: Double
        public var secondsToRecover: Double
        public var processIDBefore: Int32
        public var processIDAfter: Int32
        public var peopleAfter: Int

        public init(
            failure: String, secondsToFail: Double, secondsToRecover: Double, processIDBefore: Int32,
            processIDAfter: Int32, peopleAfter: Int
        ) {
            self.failure = failure
            self.secondsToFail = secondsToFail
            self.secondsToRecover = secondsToRecover
            self.processIDBefore = processIDBefore
            self.processIDAfter = processIDAfter
            self.peopleAfter = peopleAfter
        }
    }
}

public struct ReachReport: Codable, Sendable {
    /// The sandboxed service, built exactly as it would ship plus the attempts.
    public var sandboxed: [Attempt]
    /// The same program without a sandbox, to prove the attempts are real.
    public var unconfined: [Attempt]

    public init(sandboxed: [Attempt], unconfined: [Attempt]) {
        self.sandboxed = sandboxed
        self.unconfined = unconfined
    }

    public struct Attempt: Codable, Sendable {
        public var kind: String
        public var reached: Bool
        public var problem: String?
    }
}

