import Foundation

/// A color as hue / saturation / brightness, each 0...1. Kept free of AppKit and SwiftUI so it can be tested;
/// the menu bar and the history window convert it to their own color types.
struct BudgetColor: Equatable {
    var hue: Double
    var saturation = 1.0
    var brightness = 1.0
}

/// Daily budgets and the color that says how a day's spend compares with its budget.
enum Budget {
    // MARK: Color

    /// A spend of this many times the day's budget is fully red.
    static let redRatio = 16.0

    /// Position along the curve -> hue. Positions 0...1 are the linear part (blue, green, yellow, then orange at
    /// exactly the budget), and 1...2 the logarithmic part (orange, then red at `redRatio` times the budget).
    private static let stops: [(position: Double, hue: Double)] = [
        (0, 0.58),        // blue
        (1.0 / 3, 0.33),  // green
        (2.0 / 3, 0.15),  // yellow
        (1, 0.08),        // orange
        (2, 0),           // red
    ]

    /// Where `ratio` (spend / budget) sits on the curve, 0...2. Linear up to the budget, then log2 so that
    /// 1x, 2x, 4x, 8x and 16x the budget are equally far apart.
    static func position(ratio: Double) -> Double {
        if ratio.isNaN || ratio <= 0 { return 0 }
        if ratio <= 1 { return ratio }
        return min(1 + log2(ratio) / log2(redRatio), 2)   // infinity lands on 2 too
    }

    /// The color for a spend of `ratio` times its budget, at full saturation and brightness.
    static func color(ratio: Double) -> BudgetColor {
        let p = position(ratio: ratio)
        for i in 1..<stops.count where p <= stops[i].position {
            let (a, b) = (stops[i - 1], stops[i])
            let t = (p - a.position) / (b.position - a.position)
            return BudgetColor(hue: a.hue + (b.hue - a.hue) * t)
        }
        return BudgetColor(hue: stops[stops.count - 1].hue)
    }

    /// Spend compared with budget. With no budget left, any spend at all is off the scale.
    static func ratio(spend: Double, budget: Double) -> Double {
        if budget > 0 { return spend / budget }
        return spend > 0 ? .infinity : 0
    }

    // MARK: Budget

    static func daysInMonth(of date: Date, calendar: Calendar) -> Int {
        calendar.range(of: .day, in: .month, for: date)?.count ?? 30
    }

    /// What one day may cost, from a budget for the period (a week or a month) that the day is part of.
    ///
    /// Normally the budget not yet spent, shared evenly over the days left including this one, so staying on budget
    /// every day lands exactly on the budget. Once the period's total is over the budget there is nothing left to
    /// share, so each day just gets an even slice of the whole budget.
    /// - Parameters:
    ///   - spentBefore: spend in the period before this day started.
    ///   - periodTotal: spend in the period so far, this day included.
    ///   - dayOfPeriod: 1 for the first day of the period.
    static func daily(budget: Double, spentBefore: Double, periodTotal: Double, dayOfPeriod: Int, daysInPeriod: Int) -> Double {
        let even = budget / Double(daysInPeriod)
        let remaining = budget - spentBefore
        guard periodTotal <= budget, remaining > 0 else { return even }
        return remaining / Double(max(daysInPeriod - dayOfPeriod + 1, 1))
    }

    /// Today's budget. `month` includes `today`.
    static func today(limit: Double, today: Double, month: Double, now: Date, calendar: Calendar) -> Double {
        daily(budget: limit, spentBefore: month - today, periodTotal: month,
              dayOfPeriod: calendar.component(.day, from: now), daysInPeriod: daysInMonth(of: now, calendar: calendar))
    }

    // MARK: Month pace

    /// What a period (a week or a month) may have cost by the end of `dayOfPeriod`: its budget spread evenly over its
    /// days, today counted as a whole day (the same way `daily` counts it).
    static func paceBudget(budget: Double, dayOfPeriod: Int, daysInPeriod: Int) -> Double {
        budget * Double(dayOfPeriod) / Double(max(daysInPeriod, 1))
    }

    /// The month's spend compared with `paceBudget`, for coloring the menu bar pie with the same curve as a
    /// day. 1 is exactly on pace. The limit is a preference rather than an enforced cap, so going over it just pushes
    /// the color on toward red.
    static func monthRatio(limit: Double, month: Double, now: Date, calendar: Calendar) -> Double {
        ratio(spend: month,
              budget: paceBudget(budget: limit, dayOfPeriod: calendar.component(.day, from: now),
                                 daysInPeriod: daysInMonth(of: now, calendar: calendar)))
    }

    /// Today's share of the month's spend at which the menu bar pie marks where today's spend begins.
    static let notableTodayShare = 0.1

    /// Whether today is enough of this month's spend to be worth marking in the pie.
    static func isTodayNotable(today: Double, month: Double) -> Bool {
        month > 0 && today / month >= notableTodayShare
    }

    // MARK: Month to date

    /// One day of the month-to-date graph: a bar from `before` to `after` (the running total).
    struct Day: Identifiable {
        let day: Int
        let before: Double
        let cost: Double
        /// Nil when no monthly budget is set: the day then has nothing to be compared with.
        let budget: Double?
        var after: Double { before + cost }
        var ratio: Double? { budget.map { Budget.ratio(spend: cost, budget: $0) } }
        var id: Int { day }
    }

    /// Day 1 up to the day of `now`, with running totals and each day's budget. Days with no usage are included.
    static func monthDays(daily spend: [Date: Double], limit: Double?, now: Date, calendar: Calendar) -> [Day] {
        let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: now))!
        let today = calendar.component(.day, from: now)
        let length = daysInMonth(of: now, calendar: calendar)
        let costs: [Double] = (1...today).map { day in
            let date = calendar.startOfDay(for: calendar.date(byAdding: .day, value: day - 1, to: monthStart)!)
            return spend[date] ?? 0
        }
        let total = costs.reduce(0, +)
        var before = 0.0
        return costs.enumerated().map { index, cost in
            let day = index + 1
            let entry = Day(day: day, before: before, cost: cost,
                            budget: limit.map { daily(budget: $0, spentBefore: before, periodTotal: total, dayOfPeriod: day, daysInPeriod: length) })
            before += cost
            return entry
        }
    }
}
