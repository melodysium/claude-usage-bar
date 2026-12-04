import Foundation

/// The words for the tooltip, the accessibility label and the dropdown's usage lines. They describe scopes, not
/// elements: each scope that has an element appears once, in the order its first element appears.
enum Descriptions {
    /// The scopes present in the menu bar, in element order, each once.
    static func scopes(in menuBar: MenuBar) -> [Scope] {
        var seen: [Scope] = []
        for element in menuBar.elements where !seen.contains(element.scope) { seen.append(element.scope) }
        return seen
    }

    /// The "show cents below" rule for amounts in the tooltip and the dropdown: the one on the first element of that
    /// scope that has the setting (not every text element does), otherwise the default.
    static func centsBelow(for scope: Scope, in menuBar: MenuBar) -> Double {
        let setting = menuBar.elements.first { $0.scope == scope && $0.centsBelow != nil }?.centsBelow
        return (setting ?? .default).threshold
    }

    /// "$3 today (budget $12), $41 of $100 this month": the part after "Claude usage (estimated): " in the tooltip.
    static func summary(_ menuBar: MenuBar, readings: Readings) -> String {
        scopes(in: menuBar).map { scope in
            let cents = centsBelow(for: scope, in: menuBar)
            let reading = readings[scope]
            let amount = reading.spend.map { Format.dollars($0, centsBelow: cents) } ?? Resolve.pendingText
            let budget = reading.budget.map { Format.dollars($0, centsBelow: cents) }
            switch scope {
            case .day: return "\(amount) today" + (budget.map { " (budget \($0))" } ?? "")
            case .week: return budget.map { "\(amount) of \($0) this week" } ?? "\(amount) this week"
            case .month: return budget.map { "\(amount) of \($0) this month" } ?? "\(amount) this month"
            }
        }.joined(separator: ", ")
    }

    /// One line per scope present, for the dropdown. With no elements there are no lines.
    static func dropdownLines(_ menuBar: MenuBar, readings: Readings) -> [String] {
        scopes(in: menuBar).map { scope in
            let cents = centsBelow(for: scope, in: menuBar)
            let reading = readings[scope]
            let amount = reading.spend.map { Format.dollars($0, centsBelow: cents) } ?? Resolve.pendingText
            let budget = reading.budget.map { Format.dollars($0, centsBelow: cents) }
            switch scope {
            case .day:
                return "Today: \(amount)" + (budget.map { " (budget \($0) to stay on track)" } ?? "")
            case .week, .month:
                let name = scope == .week ? "This week" : "This month"
                guard let budget = budget, let spend = reading.spend, let b = reading.budget else { return "\(name): \(amount)" }
                let percent = Int(Budget.ratio(spend: spend, budget: b).isFinite ? (spend / b * 100).rounded() : 0)
                return "\(name): \(amount) of \(budget) (\(percent)%)"
            }
        }
    }
}
