import Foundation

func testDescriptions() {
    let apr15 = localStamp(2020, 4, 15)
    let summary = makeSummary([(localStamp(2020, 4, 1), 10), (localStamp(2020, 4, 12), 20), (localStamp(2020, 4, 13), 5), (apr15, 3)], now: apr15)
    let monthly = makeReadings(summary, Budgets(monthly: 300))
    let blank = makeReadings(summary, Budgets())

    func bar(_ elements: Element...) -> MenuBar { MenuBar(elements: elements)! }
    let dayAndMonth = bar(Element(type: .usageText, scope: .day), Element(type: .pie, scope: .month))

    check(Descriptions.scopes(in: bar(Element(type: .pie, scope: .month), Element(type: .usageText, scope: .day), Element(type: .dot, scope: .month)))
          == [.month, .day], "scopes appear once each, in the order their first element appears")
    check(Descriptions.scopes(in: MenuBar()).isEmpty, "no elements: no scopes")

    // The cents rule comes from the first element of the scope that has the setting.
    let rule = bar(Element(type: .percentText, scope: .day), Element(type: .usageText, scope: .day, centsBelow: CentsSetting.never),
                   Element(type: .budgetText, scope: .day, centsBelow: CentsSetting.always), Element(type: .pie, scope: .week))
    check(Descriptions.centsBelow(for: .day, in: rule) == 0, "the first text element with a cents setting decides, skipping percent text")
    check(Descriptions.centsBelow(for: .week, in: rule) == 100 && Descriptions.centsBelow(for: .month, in: rule) == 100,
          "a scope with no such element uses 100")

    check(Descriptions.summary(dayAndMonth, readings: monthly) == "$3.00 today (budget $16.56), $38.00 of $300 this month",
          "the summary: today with its budget, the month against its budget")
    check(Descriptions.summary(dayAndMonth, readings: blank) == "$3.00 today, $38.00 this month", "without budgets the budget parts are left out")
    check(Descriptions.summary(bar(Element(type: .usageText, scope: .day), Element(type: .barHorizontal, scope: .week)), readings: monthly)
          == "$3.00 today (budget $16.56), $28.00 of $70.00 this week", "a week appears when it has an element, and not otherwise")
    check(Descriptions.summary(MenuBar(), readings: monthly) == "", "no elements: nothing to say")
    check(Descriptions.summary(bar(Element(type: .usageText, scope: .day, centsBelow: CentsSetting.never), Element(type: .pie, scope: .day)), readings: monthly)
          == "$3 today (budget $17)", "the cents rule applies to the budget too")

    check(Descriptions.dropdownLines(dayAndMonth, readings: monthly)
          == ["Today: $3.00 (budget $16.56 to stay on track)", "This month: $38.00 of $300 (13%)"], "dropdown lines: one per scope present")
    check(Descriptions.dropdownLines(dayAndMonth, readings: blank) == ["Today: $3.00", "This month: $38.00"], "dropdown lines without budgets")
    check(Descriptions.dropdownLines(MenuBar(), readings: monthly).isEmpty, "no elements: no usage lines")

    // Pending scopes say so, never a partial amount.
    let apr2 = localStamp(2020, 4, 2)
    let early = makeSummary([(localStamp(2020, 3, 29), 4), (apr2, 2)], now: apr2)
    let pending = makeReadings(early, Budgets(monthly: 300), firstWeekday: 7)
    let weekBar = bar(Element(type: .usageText, scope: .week), Element(type: .usageText, scope: .month))
    check(Descriptions.summary(weekBar, readings: pending) == "… this week, $2.00 of $300 this month"
          && Descriptions.dropdownLines(weekBar, readings: pending)[0] == "This week: …", "a pending week reads …, not a partial total")
}
