import Foundation
import ProjectModel

/// Says which day something is written on: the date on the author's calendar, where they are now.
public struct WritingClock: Sendable {
    public var now: @Sendable () -> Date
    public var timeZone: @Sendable () -> TimeZone

    public init(
        now: @escaping @Sendable () -> Date = { .now }, timeZone: @escaping @Sendable () -> TimeZone = { .autoupdatingCurrent }
    ) {
        self.now = now
        self.timeZone = timeZone
    }

    public var today: CalendarDay { CalendarDay(now(), in: timeZone()) }
}
