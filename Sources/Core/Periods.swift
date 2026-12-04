import Foundation

/// The one place calendars are built, so the scanner, the menu bar and the History window cut days, weeks and months
/// the same way. Time zone and first weekday come in as plain values; the app reads the machine's own at its edge.
enum Periods {
    /// A Gregorian calendar in `timeZone` whose weeks start on `firstWeekday` (1 = Sunday … 7 = Saturday).
    static func calendar(timeZone: TimeZone, firstWeekday: Int = 1) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.firstWeekday = min(max(firstWeekday, 1), 7)
        return calendar
    }

    /// The first moment of the week containing `date`, on the calendar's first weekday.
    static func startOfWeek(containing date: Date, calendar: Calendar) -> Date {
        calendar.dateInterval(of: .weekOfYear, for: date)!.start
    }

    /// The first moment of the month containing `date`.
    static func startOfMonth(containing date: Date, calendar: Calendar) -> Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: date))!
    }
}
