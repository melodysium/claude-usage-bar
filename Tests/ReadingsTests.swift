import Foundation

func testReadings() {
    // Wednesday 2020-04-15, a Sunday-start week that began April 12 (day 4 of 7), day 15 of a 30-day month.
    let apr15 = localStamp(2020, 4, 15)
    let summary = makeSummary([(localStamp(2020, 4, 1), 10), (localStamp(2020, 4, 12), 20), (localStamp(2020, 4, 13), 5), (apr15, 3)], now: apr15)

    // Which budget applies.
    check(Budgets(monthly: 300).source(for: .day) == .month && Budgets(monthly: 300).source(for: .week) == .month
          && Budgets(monthly: 300).source(for: .month) == .month, "a monthly budget covers every scope")
    check(Budgets(weekly: 70).source(for: .day) == .week && Budgets(weekly: 70).source(for: .week) == .week
          && Budgets(weekly: 70).source(for: .month) == nil, "a weekly budget covers the week and its days, not the month")
    check(Budgets(monthly: 300, weekly: 70, daily: 20).source(for: .day) == .day
          && Budgets(monthly: 300, weekly: 70).source(for: .day) == .week
          && Budgets(monthly: 300, daily: 20).source(for: .week) == .month, "a scope uses its own budget first, then the next higher scope's")
    check(Budgets(daily: 20).source(for: .week) == nil && Budgets(daily: 20).source(for: .month) == nil && Budgets().source(for: .day) == nil,
          "a daily budget covers only the day, and with none set nothing is covered")

    // Spend.
    let none = makeReadings(summary, Budgets())
    check(close(none.day.spend ?? -1, 3) && close(none.week.spend ?? -1, 28) && close(none.month.spend ?? -1, 38),
          "spend for the day, the week from its start, and the month")
    check(none.day.budget == nil && none.week.budget == nil && none.month.budget == nil && none.day.pace == nil, "no budget set: no budget and no pace")
    check(none.day.budgetSource == nil && none.week.budgetSource == nil && none.month.budgetSource == nil, "no budget set: no source either")

    // A monthly budget only: the day is what is left shared over the days left, the week is a flat share of the month.
    let monthly = makeReadings(summary, Budgets(monthly: 300))
    check(close(monthly.month.budget ?? -1, 300) && close(monthly.month.pace ?? -1, 150), "month: the budget, and half of it by day 15 of 30")
    check(close(monthly.week.budget ?? -1, 300 * 7 / 30) && close(monthly.week.pace ?? -1, 70 * 4 / 7), "week from a monthly budget: 7/30 of it, paced by 4 of 7 days")
    check(close(monthly.day.budget ?? -1, (300 - 35) / 16.0) && close(monthly.day.pace ?? -1, (300 - 35) / 16.0),
          "day from a monthly budget: what is left over the days left, today included")

    // A weekly budget: the day is what is left of the week over the days left in it.
    let weekly = makeReadings(summary, Budgets(weekly: 70))
    check(close(weekly.week.budget ?? -1, 70) && close(weekly.week.pace ?? -1, 40), "week: its own budget, paced by 4 of 7 days")
    check(close(weekly.day.budget ?? -1, (70 - 25) / 4.0), "day from a weekly budget: $45 left over the 4 days from Wednesday to Saturday")
    check(weekly.month.budget == nil && weekly.month.budgetSource == nil, "a weekly budget gives the month none")

    // A daily budget is used as it is.
    let daily = makeReadings(summary, Budgets(daily: 20))
    check(close(daily.day.budget ?? -1, 20) && close(daily.day.pace ?? -1, 20) && daily.week.budget == nil, "day: its own budget, as is")

    // Over its budget there is nothing left to share, so a day gets an even slice of the whole.
    let over = makeSummary([(localStamp(2020, 4, 12), 100), (apr15, 3)], now: apr15)
    check(close(makeReadings(over, Budgets(weekly: 70)).day.budget ?? -1, 10), "a week over its budget gives each day budget / 7")

    // Pending: the scan does not cover the whole scope.
    let apr2 = localStamp(2020, 4, 2)
    let early = makeSummary([(localStamp(2020, 3, 29), 4), (localStamp(2020, 4, 1), 6), (apr2, 2)], now: apr2, firstWeekday: 1)
    check(early.coversFrom == day(localStamp(2020, 3, 29)), "a Sunday-start week holding April 2 began on March 29")
    let saturdayWeeks = makeReadings(early, Budgets(monthly: 300, weekly: 70, daily: 20), firstWeekday: 7)
    check(saturdayWeeks.week.isPending && saturdayWeeks.week.spend == nil && saturdayWeeks.week.budget == nil,
          "a week that starts before the scan's coverage is pending, not under-reported")
    check(!saturdayWeeks.month.isPending && !saturdayWeeks.day.isPending, "the month and the day are still known")
    let dayFromWeek = makeReadings(early, Budgets(weekly: 70), firstWeekday: 7)
    check(dayFromWeek.week.isPending && dayFromWeek.day.isPending, "a day whose budget is shared out of a pending week is pending too")
    check(!makeReadings(early, Budgets(weekly: 70), firstWeekday: 1).week.isPending, "the same week with the weekday it was scanned with is known")
    let atBoundary = makeReadings(early, Budgets(), firstWeekday: 1)
    check(!atBoundary.week.isPending && close(atBoundary.week.spend ?? -1, 12), "a week starting exactly where coverage starts is known")
    let elsewhere = TimeZone(identifier: summary.inputs.timeZone.identifier == "Pacific/Kiritimati" ? "America/Los_Angeles" : "Pacific/Kiritimati")!
    let wrongZone = makeReadings(summary, Budgets(monthly: 300), timeZone: elsewhere)
    check(wrongZone.day.isPending && wrongZone.week.isPending && wrongZone.month.isPending, "a scan cut in another time zone is pending throughout")
    check(wrongZone.day.budgetSource == .month, "a pending reading still says where its budget would come from")
}
