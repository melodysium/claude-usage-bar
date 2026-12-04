import Foundation

func testBudget() {
    // Budget colors: blue at 0, orange at the budget, red at 16x, and log-spaced in between.
    func hue(_ ratio: Double) -> Double { Budget.color(ratio: ratio).hue }
    check(hue(0) == 0.58 && hue(-5) == 0.58 && hue(.nan) == 0.58, "no spend (or nonsense) is blue")
    check(close(hue(1), 0.08), "exactly the budget is orange")
    check(close(hue(16), 0) && close(hue(1000), 0) && close(hue(.infinity), 0), "16x and beyond is red")
    check(close(hue(1.0 / 3), 0.33) && close(hue(2.0 / 3), 0.15), "green and yellow sit a third of the way along")
    let linearHues = stride(from: 0.0, through: 1.0, by: 0.05).map(hue)
    check(zip(linearHues, linearHues.dropFirst()).allSatisfy { $0 > $1 }, "hue falls steadily up to the budget")
    let logSteps = [1.0, 2, 4, 8, 16].map { Budget.position(ratio: $0) }
    check(zip(logSteps, logSteps.dropFirst()).allSatisfy { close($1 - $0, 0.25) }, "1x, 2x, 4x, 8x, 16x are evenly spaced: \(logSteps)")
    check(close(Budget.position(ratio: 0.5), 0.5), "linear below the budget")
    check(Budget.color(ratio: 3).saturation == 1 && Budget.color(ratio: 3).brightness == 1, "curve colors are full strength")
    check(Budget.ratio(spend: 3, budget: 2) == 1.5 && Budget.ratio(spend: 0, budget: 0) == 0
          && Budget.ratio(spend: 1, budget: 0) == .infinity, "ratio, including no budget left")

    // Budgets: the unspent limit shared over the days left, or an even slice once over the limit.
    check(close(Budget.daily(budget: 300, spentBefore: 0, periodTotal: 10, dayOfPeriod: 1, daysInPeriod: 30), 10), "day 1: limit / days")
    check(close(Budget.daily(budget: 300, spentBefore: 100, periodTotal: 120, dayOfPeriod: 11, daysInPeriod: 30), 10),
          "$200 left over 20 days (day 11 to 30) is $10")
    check(close(Budget.daily(budget: 300, spentBefore: 250, periodTotal: 260, dayOfPeriod: 30, daysInPeriod: 30), 50), "last day: all that's left")
    check(close(Budget.daily(budget: 300, spentBefore: 290, periodTotal: 310, dayOfPeriod: 20, daysInPeriod: 30), 10),
          "over the limit: limit / days, however much was left")
    check(close(Budget.daily(budget: 300, spentBefore: 300, periodTotal: 300, dayOfPeriod: 20, daysInPeriod: 30), 10),
          "nothing left to share falls back to the even slice")
    check(Budget.daysInMonth(of: feb2020, calendar: cal) == 29, "leap February")
    check(close(Budget.today(limit: 290, today: 5, month: 105, now: feb2020, calendar: cal), 190.0 / Double(29 - cal.component(.day, from: feb2020) + 1)),
          "today's budget leaves out today's own spend")

    let days = Budget.monthDays(daily: [day(feb3): 30, day(localStamp(2020, 2, 1)): 10], limit: 290, now: nowPoint, calendar: cal)
    check(days.map(\.day) == [1, 2, 3], "month days run from 1 to today")
    check(days.map(\.before) == [0, 10, 10] && days.map(\.after) == [10, 10, 40], "running totals; empty days are flat")
    check(close(days[0].budget ?? -1, 10) && close(days[1].budget ?? -1, 280.0 / 28) && close(days[2].budget ?? -1, 280.0 / 27),
          "each day's budget uses only what was spent before it: \(days.map { $0.budget ?? -1 })")
    let over = Budget.monthDays(daily: [day(feb3): 400], limit: 290, now: nowPoint, calendar: cal)
    check(over.allSatisfy { close($0.budget ?? -1, 10) }, "over the limit every day uses limit / days")

    let unbudgeted = Budget.monthDays(daily: [day(feb3): 30, day(localStamp(2020, 2, 1)): 10], limit: nil, now: nowPoint, calendar: cal)
    check(unbudgeted.map(\.day) == [1, 2, 3] && unbudgeted.map(\.before) == days.map(\.before) && unbudgeted.map(\.after) == days.map(\.after),
          "with no monthly budget the days and running totals are the same")
    check(unbudgeted.allSatisfy { $0.budget == nil && $0.ratio == nil }, "with no monthly budget no day has a budget or a ratio")
    check(days.allSatisfy { $0.ratio != nil }, "with a budget every day has a ratio")

    // Month pace: the month's spend against the limit spread evenly over the days so far (today counted whole).
    // The same functions serve a week: a weekly budget shared over the days of a seven-day period.
    check(close(Budget.daily(budget: 70, spentBefore: 0, periodTotal: 4, dayOfPeriod: 1, daysInPeriod: 7), 10), "week, day 1: budget / 7")
    check(close(Budget.daily(budget: 70, spentBefore: 20, periodTotal: 25, dayOfPeriod: 3, daysInPeriod: 7), 10),
          "week: $50 left over the 5 days from day 3 to 7 is $10")
    check(close(Budget.daily(budget: 70, spentBefore: 60, periodTotal: 75, dayOfPeriod: 5, daysInPeriod: 7), 10), "week over its budget: an even slice")
    check(close(Budget.paceBudget(budget: 70, dayOfPeriod: 3, daysInPeriod: 7), 30), "week pace: 3 of 7 days is three tenths of 70")
    check(close(Budget.paceBudget(budget: 300, dayOfPeriod: 15, daysInPeriod: 30), 150), "halfway through: half the limit")
    check(close(Budget.paceBudget(budget: 290, dayOfPeriod: 29, daysInPeriod: 29), 290), "last day: the whole limit")
    func paceRatio(_ month: Double, now: Date = feb2020) -> Double { Budget.monthRatio(limit: 290, month: month, now: now, calendar: cal) }
    check(close(paceRatio(290.0 * 15 / 29), 1) && close(Budget.position(ratio: paceRatio(290.0 * 15 / 29)), 1), "exactly on pace is orange")
    check(close(Budget.position(ratio: paceRatio(290.0 * 15 / 29 / 2)), 0.5), "half the pace is halfway along blue to orange")
    check(close(Budget.position(ratio: paceRatio(290.0 * 15 / 29 * 2)), 1.25), "2x the pace is a quarter of the way to red")
    check(close(Budget.position(ratio: paceRatio(290.0 * 15 / 29 * 4)), 1.5), "4x the pace is halfway to red")
    check(paceRatio(0) == 0, "no spend is blue")
    check(Budget.monthRatio(limit: 0, month: 1, now: feb2020, calendar: cal) == .infinity, "spend with no limit is off the scale")
    check(close(Budget.monthRatio(limit: 290, month: 290, now: iso.date(from: localStamp(2020, 2, 29))!, calendar: cal), 1),
          "the whole limit spent by the end of the month is exactly on pace")
    check(Budget.isTodayNotable(today: 10, month: 100) && !Budget.isTodayNotable(today: 9.9, month: 100),
          "today is notable from a tenth of the month's spend")
    check(!Budget.isTodayNotable(today: 0, month: 0) && Budget.isTodayNotable(today: 5, month: 5), "no spend: not notable; all of it today: notable")
}
