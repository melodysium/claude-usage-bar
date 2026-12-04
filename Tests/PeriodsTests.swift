import Foundation

func testPeriods() {
    let zone = TimeZone(identifier: "America/New_York")!
    let gregorian = Periods.calendar(timeZone: zone)
    check(gregorian.identifier == .gregorian && gregorian.timeZone == zone, "the calendar is Gregorian in the given zone")
    check(gregorian.firstWeekday == 1, "weeks start on Sunday unless told otherwise")
    check(Periods.calendar(timeZone: zone, firstWeekday: 0).firstWeekday == 1
          && Periods.calendar(timeZone: zone, firstWeekday: 9).firstWeekday == 7, "an out-of-range first weekday is clamped")

    // Wednesday 2020-02-12, mid-afternoon in New York. Every weekday choice must give a week that holds the date,
    // starts on that weekday, and is exactly seven calendar days long (also across a daylight saving change).
    let wednesday = DateComponents(calendar: gregorian, timeZone: zone, year: 2020, month: 2, day: 12, hour: 15).date!
    for firstWeekday in 1...7 {
        let calendar = Periods.calendar(timeZone: zone, firstWeekday: firstWeekday)
        let start = Periods.startOfWeek(containing: wednesday, calendar: calendar)
        let end = calendar.date(byAdding: .day, value: 7, to: start)!
        check(calendar.component(.weekday, from: start) == firstWeekday && start <= wednesday && wednesday < end
              && calendar.startOfDay(for: start) == start, "week starting on weekday \(firstWeekday) holds the date and starts at midnight")
    }
    let monday = Periods.calendar(timeZone: zone, firstWeekday: 2)
    let marchWeek = DateComponents(calendar: monday, timeZone: zone, year: 2020, month: 3, day: 11, hour: 9).date!
    let marchStart = Periods.startOfWeek(containing: marchWeek, calendar: monday)
    check(monday.dateComponents([.month, .day, .hour], from: marchStart) == DateComponents(month: 3, day: 9, hour: 0),
          "a week that spans the March daylight saving change still starts at local midnight on Monday")
    let sundayMidnight = DateComponents(calendar: gregorian, timeZone: zone, year: 2020, month: 2, day: 9).date!
    check(Periods.startOfWeek(containing: sundayMidnight, calendar: gregorian) == sundayMidnight, "midnight on the first weekday is its own week start")
    let lastMoment = gregorian.date(byAdding: .second, value: -1, to: sundayMidnight)!
    check(Periods.startOfWeek(containing: lastMoment, calendar: gregorian) == gregorian.date(byAdding: .day, value: -7, to: sundayMidnight)!,
          "the last second before the week start belongs to the previous week")

    let februaryStart = Periods.startOfMonth(containing: wednesday, calendar: gregorian)
    check(gregorian.dateComponents([.year, .month, .day, .hour], from: februaryStart) == DateComponents(year: 2020, month: 2, day: 1, hour: 0),
          "the month starts at local midnight on the 1st")
    let firstOfApril = DateComponents(calendar: gregorian, timeZone: zone, year: 2020, month: 4, day: 1, hour: 8).date!
    let aprilWeek = Periods.startOfWeek(containing: firstOfApril, calendar: gregorian)
    check(gregorian.dateComponents([.month, .day], from: aprilWeek) == DateComponents(month: 3, day: 29), "a week may start in the previous month")
}
