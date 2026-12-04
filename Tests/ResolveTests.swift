import Foundation

func testResolve() {
    let apr15 = localStamp(2020, 4, 15)
    // Today $3, this week $28 (from April 12), this month $38. With a $300 monthly budget: today's budget is
    // 265 / 16, the week's is 70 (paced to 40 by day 4 of 7) and the month's is 300 (paced to 150 by day 15 of 30).
    let summary = makeSummary([(localStamp(2020, 4, 1), 10), (localStamp(2020, 4, 12), 20), (localStamp(2020, 4, 13), 5), (apr15, 3)], now: apr15)
    let budgets = Budgets(monthly: 300)
    let readings = makeReadings(summary, budgets)
    let blank = makeReadings(summary, Budgets())

    func one(_ element: Element, _ readings: Readings = readings, _ budgets: Budgets = budgets) -> ResolvedElement {
        Resolve.resolve(MenuBar(elements: [element])!, readings: readings, budgets: budgets)[0]
    }
    func curve(_ ratio: Double) -> ResolvedColor { .curve(Budget.color(ratio: ratio)) }
    let dayBudget = 265.0 / 16

    // Text types.
    let usageDay = one(Element(type: .usageText, scope: .day))
    check(usageDay.text == "$3.00" && usageDay.color == curve(3 / dayBudget), "usage text: the spend, colored by spend against the day's budget")
    check(one(Element(type: .usageText, scope: .week)).color == curve(28.0 / 40), "week color compares the spend with the pace, not the whole budget")
    check(one(Element(type: .usageText, scope: .month, centsBelow: CentsSetting.never)).text == "$38"
          && one(Element(type: .usageText, scope: .month)).text == "$38.00", "an element's own cents setting decides its amount")
    check(one(Element(type: .usageText, scope: .month, color: .fixedAuto)).color == .menuBar
          && one(Element(type: .usageText, scope: .month, color: .fixedHex(HexColor("#A1B2C3")!))).color == .fixed(HexColor("#a1b2c3")!),
          "fixed colors do not depend on the spend")
    check(one(Element(type: .budgetText, scope: .day)).text == "$16.56" && one(Element(type: .budgetText, scope: .month)).text == "$300", "budget text: the scope's budget")
    check(one(Element(type: .percentText, scope: .month)).text == "13%" && one(Element(type: .percentText, scope: .day)).text == "18%",
          "percent text: spend as a share of the budget")
    check(one(Element(type: .remainingText, scope: .month)).text == "$262", "remaining text: budget minus spend")

    // Over the budget, and the percentage cap.
    let big = makeSummary([(apr15, 400)], now: apr15)
    check(one(Element(type: .remainingText, scope: .month, centsBelow: CentsSetting.never), makeReadings(big, budgets)).text == "-$100", "over budget the remainder is negative")
    let huge = makeSummary([(apr15, 1_000_000)], now: apr15)
    check(one(Element(type: .percentText, scope: .month), makeReadings(huge, budgets)).text == "9999%", "percentages stop at 9999%")

    // Graphics.
    let pie = one(Element(type: .pie, scope: .month))
    check(close(pie.fill, 38.0 / 300) && !pie.outlineOnly && pie.color == curve(38.0 / 150) && pie.text == "", "pie: filled to spend over budget, colored by pace")
    check([ElementType.ring, .barHorizontal, .barVertical].allSatisfy { close(one(Element(type: $0, scope: .month)).fill, 38.0 / 300) },
          "ring and bars fill the same way")
    check(one(Element(type: .pie, scope: .month), makeReadings(big, budgets)).fill == 1, "a full pie stops at full")

    // The marker.
    let heavyToday = makeSummary([(localStamp(2020, 4, 1), 80), (apr15, 20)], now: apr15)
    let heavy = makeReadings(heavyToday, budgets)
    check(close(one(Element(type: .pie, scope: .month, marker: .today), heavy).todayFraction, 20.0 / 300), "marker: today's share of the budget when today is a tenth of the spend")
    check(one(Element(type: .pie, scope: .month, marker: .today)).todayFraction == 0, "marker: nothing when today is under a tenth of the spend")
    check(one(Element(type: .pie, scope: .month, marker: .off), heavy).todayFraction == 0, "marker off: nothing")
    check(one(Element(type: .pie, scope: .month, marker: .today), makeReadings(heavyToday, Budgets())).todayFraction == 0, "marker without a budget: nothing")

    // Dot.
    check(one(Element(type: .dot, scope: .day)).color == curve(3 / dayBudget) && one(Element(type: .dot, scope: .day), blank, Budgets()).color == .neutral,
          "dot: the curve color, or a neutral dot with no budget")
    check(one(Element(type: .dot, scope: .day, color: .fixedAuto), blank, Budgets()).color == .menuBar, "dot with a fixed color needs no budget")

    // No budget anywhere.
    let none = Budgets()
    check(one(Element(type: .usageText, scope: .day), blank, none).text == "$3.00" && one(Element(type: .usageText, scope: .day), blank, none).color == .menuBar,
          "no budget: usage text shows the spend in the menu bar's color")
    check([ElementType.budgetText, .percentText, .remainingText].allSatisfy { one(Element(type: $0, scope: .day), blank, none).text == "?" },
          "no budget: budget, percent and remaining text show ?")
    check([ElementType.pie, .ring, .barHorizontal, .barVertical].allSatisfy { let r = one(Element(type: $0, scope: .week), blank, none); return r.outlineOnly && r.fill == 0 },
          "no budget: graphics are an empty outline")
    check(one(Element(type: .budgetText, scope: .week), blank, none).missingBudget == .week
          && one(Element(type: .usageText, scope: .day), blank, none).missingBudget == .day
          && one(Element(type: .usageText, scope: .day, color: .fixedAuto), blank, none).missingBudget == nil
          && one(Element(type: .usageText, scope: .day)).missingBudget == nil, "a missing budget is flagged only for an element that needs one")

    // Labels pass through exactly as written.
    let labelled = one(Element(type: .usageText, scope: .day, labelPrefix: ElementLabel(text: " D: ", color: .element),
                               labelSuffix: ElementLabel(text: "/d ", color: .menuBarColor)))
    check(labelled.prefix == ResolvedLabel(text: " D: ", usesElementColor: true) && labelled.suffix == ResolvedLabel(text: "/d ", usesElementColor: false),
          "labels keep their spaces and their color choice")

    // Pending: nothing numeric is ever shown.
    let apr2 = localStamp(2020, 4, 2)
    let early = makeSummary([(localStamp(2020, 3, 29), 4), (apr2, 2)], now: apr2)
    let pending = makeReadings(early, Budgets(monthly: 300), firstWeekday: 7)
    check(pending.week.isPending, "setup: the week is pending")
    var shown: [ResolvedElement] = []
    for type in ElementType.allCases { shown.append(one(Element(type: type, scope: .week), pending, Budgets(monthly: 300))) }
    check(shown.allSatisfy { $0.text.rangeOfCharacter(from: .decimalDigits) == nil && !$0.text.contains("$") && $0.fill == 0 && $0.todayFraction == 0 },
          "a pending reading shows no number, no amount and no fill, for every type")
    check(shown.filter { [.usageText, .budgetText, .percentText, .remainingText].contains($0.type) }.allSatisfy { $0.text == Resolve.pendingText }
          && shown.filter { [.pie, .ring, .barHorizontal, .barVertical].contains($0.type) }.allSatisfy { $0.outlineOnly }
          && shown.first { $0.type == .dot }?.color == .neutral, "pending: … for text, an outline for graphics, a neutral dot")

    // The whole list, in order.
    var bar = MenuBar()
    bar.add(Element(type: .pie, scope: .month)); bar.add(Element(type: .usageText, scope: .day))
    check(Resolve.resolve(bar, readings: readings, budgets: budgets).map(\.type) == [.pie, .usageText] && Resolve.resolve(MenuBar(), readings: readings, budgets: budgets).isEmpty,
          "elements resolve in order, and no elements resolve to nothing")
}
