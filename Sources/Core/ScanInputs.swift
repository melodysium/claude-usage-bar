import Foundation

/// Everything a scan of the logs depends on. A new scan is needed only when one of these changes; editing elements,
/// labels or budgets only redraws. Values are resolved ones (a concrete time zone and weekday, never "the locale's"),
/// so a change of the machine's time zone or first weekday shows up as a changed input.
struct ScanInputs: Equatable {
    var logsFolder: URL
    var timeZone: TimeZone
    /// 1 = Sunday … 7 = Saturday.
    var firstWeekday: Int
    var refreshSeconds: TimeInterval

    var calendar: Calendar { Periods.calendar(timeZone: timeZone, firstWeekday: firstWeekday) }

    /// The start of the earliest day a scan made at `now` must cover: the start of this week or of this month,
    /// whichever comes first.
    func coversFrom(now: Date) -> Date {
        let calendar = self.calendar
        let week = Periods.startOfWeek(containing: now, calendar: calendar)
        let month = Periods.startOfMonth(containing: now, calendar: calendar)
        return calendar.startOfDay(for: min(week, month))
    }
}
