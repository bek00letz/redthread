import Foundation
import IOKit.ps
import StoryMemory

/// Why the model is not asked just now. What plain rules can find is found all the same.
public enum Waiting: Hashable, Sendable {
    /// The author pressed Pause.
    case paused
    case lowPowerMode, lowBattery, hot
}

/// Says whether this is a good moment for work that takes long.
public protocol ReadingConditions: Sendable {
    /// Asked before every question, away from the main thread.
    var waiting: Waiting? { get }
}

public struct MacConditions: ReadingConditions {
    /// Below this, and without a cable, the battery is the author's.
    static let lowBattery = 0.2

    public init() {}

    public var waiting: Waiting? {
        let process = ProcessInfo.processInfo
        if process.isLowPowerModeEnabled { return .lowPowerMode }
        if process.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue { return .hot }
        if let battery = Self.battery, battery < Self.lowBattery { return .lowBattery }
        return nil
    }

    /// How full the battery is while the Mac runs on it. Nil with a cable, or without a battery.
    private static var battery: Double? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? == kIOPSBatteryPowerValue,
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let details = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  details[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let now = details[kIOPSCurrentCapacityKey] as? Double, let full = details[kIOPSMaxCapacityKey] as? Double, full > 0
            else { continue }
            return now / full
        }
        return nil
    }
}

/// How long things may take. Tests are in more of a hurry.
public struct ReadingPace: Sendable {
    /// The author's hands have to rest this long before anything is read.
    public var pause: Duration = .seconds(2)
    /// New answers are worked into the result after at least this long, and never more often than the working out itself
    /// can bear: it may take a tenth of the time.
    public var betweenResults: Duration = .seconds(5)
    /// How long to wait before looking again whether the model or the battery is ready.
    public var retry: Duration = .seconds(60)
    /// What was answered reaches the disk at least this often.
    public var betweenSaves: Duration = .seconds(10)
    /// Progress shows only after this long,
    public var beforeProgress: Duration = .seconds(3)
    /// and only if all of it takes at least this long. A changed scene never does.
    public var worthProgress: Duration = .seconds(30)
    public var limits = ReadingLimits()
    public var timePerPhrase: Duration = .seconds(20)
    /// For a whole chapter at once, or as much of it as the model takes.
    public var timePerChapter: Duration = .seconds(180)

    public init() {}
}
