import Foundation

extension Budgets {
    /// The scope whose amount `scope`'s budget comes from: its own if set, otherwise the next higher scope that is set.
    /// Nil when no budget applies to it.
    func source(for scope: Scope) -> Scope? {
        let candidates: [Scope]
        switch scope {
        case .day: candidates = [.day, .week, .month]
        case .week: candidates = [.week, .month]
        case .month: candidates = [.month]
        }
        return candidates.first { amount(for: $0) != nil }
    }

    /// The budget field that would give `element` a budget, or nil if it needs none or already has one. The warning
    /// row's link and the presets both use this.
    func fieldToFix(_ element: Element) -> Scope? {
        element.needsBudget && source(for: element.scope) == nil ? element.scope : nil
    }
}

/// What one scope (the day, the week or the month) has cost so far and what it may cost.
struct Reading: Equatable {
    let scope: Scope
    /// Spend in the scope. Nil while the reading is pending: the last scan does not cover the whole scope (or was cut in
    /// another time zone), so a total would be incomplete.
    let spend: Double?
    /// Today's spend, for marking today's share of a week or month.
    let todaySpend: Double?
    /// What the scope may cost, from `budgetSource`. Nil when none is set or the reading is pending.
    let budget: Double?
    /// The scope whose budget amount this one comes from; nil when no budget applies at all.
    let budgetSource: Scope?
    /// What the scope may have cost by now, for coloring: the budget times the elapsed share of a week or month, or
    /// the day's budget.
    let pace: Double?

    var isPending: Bool { spend == nil }
}

struct Readings: Equatable {
    let day: Reading
    let week: Reading
    let month: Reading

    subscript(scope: Scope) -> Reading {
        switch scope {
        case .day: return day
        case .week: return week
        case .month: return month
        }
    }

    /// Readings for `summary.updated`. Weeks start on `firstWeekday` and times are read in `timeZone`; these are the
    /// current values, which may differ from what the summary was scanned with. A scope the summary cannot total
    /// completely is pending rather than under-reported.
    static func make(summary: UsageSummary, budgets: Budgets, timeZone: TimeZone, firstWeekday: Int) -> Readings {
        let now = summary.updated
        let calendar = Periods.calendar(timeZone: summary.inputs.timeZone, firstWeekday: firstWeekday)
        let todayStart = calendar.startOfDay(for: now)
        let weekStart = Periods.startOfWeek(containing: now, calendar: calendar)
        let monthStart = Periods.startOfMonth(containing: now, calendar: calendar)
        let sameZone = summary.inputs.timeZone == timeZone
        func covered(_ start: Date) -> Bool { sameZone && start >= summary.coversFrom }

        func total(from start: Date) -> Double { summary.days.reduce(0) { $1.key >= start ? $0 + $1.value : $0 } }
        let today = summary.days[todayStart] ?? 0
        let week = total(from: weekStart)
        let month = total(from: monthStart)
        let dayOfWeek = (calendar.dateComponents([.day], from: weekStart, to: todayStart).day ?? 0) + 1
        let dayOfMonth = calendar.component(.day, from: now)
        let daysInMonth = Budget.daysInMonth(of: now, calendar: calendar)

        let monthBudget = budgets.monthly
        let weekBudget = budgets.weekly ?? budgets.monthly.map { $0 * 7 / Double(daysInMonth) }
        let dayBudget: Double?
        switch budgets.source(for: .day) {
        case .day?: dayBudget = budgets.daily
        case .week?:
            dayBudget = Budget.daily(budget: budgets.weekly!, spentBefore: week - today, periodTotal: week,
                                     dayOfPeriod: dayOfWeek, daysInPeriod: 7)
        case .month?:
            dayBudget = Budget.daily(budget: budgets.monthly!, spentBefore: month - today, periodTotal: month,
                                     dayOfPeriod: dayOfMonth, daysInPeriod: daysInMonth)
        case nil: dayBudget = nil
        }

        func reading(_ scope: Scope, available: Bool, spend: Double, budget: Double?, pace: Double?) -> Reading {
            Reading(scope: scope, spend: available ? spend : nil, todaySpend: available ? today : nil,
                    budget: available ? budget : nil, budgetSource: budgets.source(for: scope), pace: available ? pace : nil)
        }
        // A day whose budget is shared out of the week's also needs the whole week.
        let dayAvailable = covered(todayStart) && (budgets.source(for: .day) != .week || covered(weekStart))
        return Readings(
            day: reading(.day, available: dayAvailable, spend: today, budget: dayBudget, pace: dayBudget),
            week: reading(.week, available: covered(weekStart), spend: week, budget: weekBudget,
                          pace: weekBudget.map { Budget.paceBudget(budget: $0, dayOfPeriod: dayOfWeek, daysInPeriod: 7) }),
            month: reading(.month, available: covered(monthStart), spend: month, budget: monthBudget,
                           pace: monthBudget.map { Budget.paceBudget(budget: $0, dayOfPeriod: dayOfMonth, daysInPeriod: daysInMonth) }))
    }
}
