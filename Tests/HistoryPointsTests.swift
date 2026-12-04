import Foundation

func testHistoryPoints() {
    // History points: zero-filled and in order.
    var hist = UsageHistory()
    hist.updated = nowPoint
    hist.hourly[hour(feb3)] = 1.5
    hist.daily[day(feb3)] = 2.5
    hist.daily[day(jan15)] = 1
    let hourlyPoints = HistoryPoints.points(.hourly, hist, calendar: cal)
    check(hourlyPoints.count == 24 && hourlyPoints.last?.start == hour(feb3), "hourly: 24 hours ending with the current one")
    check(close(hourlyPoints.last?.cost ?? -1, 1.5) && close(hourlyPoints.first?.cost ?? -1, 0), "hourly: gaps are $0")
    let dailyPoints = HistoryPoints.points(.daily, hist, calendar: cal)
    check(dailyPoints.count == 30 && dailyPoints.last?.start == day(feb3), "daily: 30 days ending today")
    check(dailyPoints.first?.start == cal.date(byAdding: .day, value: -29, to: day(feb3)), "daily: starts 29 days before today")
    check(close(dailyPoints.map(\.cost).reduce(0, +), 2.5 + 1), "daily: totals kept (jan 15 is within 30 days of feb 3)")
    let monthlyPoints = HistoryPoints.points(.monthly, hist, calendar: cal)
    check(monthlyPoints.map(\.start) == [monthStart(jan15), monthStart(feb3)], "monthly: from first month with usage to this month")

    // Month to date: one point per day so far.
    let thisMonthPoints = HistoryPoints.points(.thisMonth, hist, calendar: cal)
    check(thisMonthPoints.count == 3 && thisMonthPoints.first?.start == cal.date(from: DateComponents(year: 2020, month: 2, day: 1)),
          "this month: day 1 through today (Feb 3)")
    check(close(thisMonthPoints.map(\.cost).reduce(0, +), 2.5) && close(thisMonthPoints.last?.cost ?? -1, 2.5),
          "this month: only this month's days count")
}
