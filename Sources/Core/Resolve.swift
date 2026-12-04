import Foundation

enum ResolvedColor: Equatable {
    /// The menu bar's own label color.
    case menuBar
    /// A muted gray, for a dot that has nothing to say.
    case neutral
    /// The blue, orange, red curve for a ratio, already evaluated.
    case curve(BudgetColor)
    case fixed(HexColor)
}

struct ResolvedLabel: Equatable {
    let text: String
    /// Whether it is drawn in the element's color rather than the menu bar's.
    let usesElementColor: Bool
}

/// Everything the status image needs to draw one element, as plain data. Drawing is untested, so this carries the
/// decisions; the drawing only turns them into pixels.
struct ResolvedElement: Equatable {
    let type: ElementType
    /// The text of a text element ("$12", "?", "…"); empty for the graphic types.
    let text: String
    /// How full a pie, ring or bar is, 0...1.
    let fill: Double
    /// A graphic type drawn as an empty outline (no budget, or not known yet).
    let outlineOnly: Bool
    /// Today's share of the fill, 0...1 of the whole, when the marker is on and today is worth marking; otherwise 0.
    let todayFraction: Double
    let color: ResolvedColor
    let prefix: ResolvedLabel
    let suffix: ResolvedLabel
    /// The scope whose budget this element is missing, for the ⚠ row.
    let missingBudget: Scope?
}

enum Resolve {
    static let pendingText = "…"
    static let maxPercent = 9999

    static func resolve(_ menuBar: MenuBar, readings: Readings, budgets: Budgets) -> [ResolvedElement] {
        menuBar.elements.map { resolve($0, reading: readings[$0.scope], budgets: budgets) }
    }

    static func resolve(_ e: Element, reading r: Reading, budgets: Budgets) -> ResolvedElement {
        let missing = budgets.fieldToFix(e)
        let cents = e.centsBelow?.threshold ?? CentsSetting.default.threshold
        let isGraphic = [.pie, .ring, .barHorizontal, .barVertical].contains(e.type)

        func make(text: String = "", fill: Double = 0, outline: Bool = false, today: Double = 0,
                  color: ResolvedColor = .menuBar) -> ResolvedElement {
            ResolvedElement(type: e.type, text: text, fill: fill, outlineOnly: outline, todayFraction: today, color: color,
                            prefix: label(e.labelPrefix), suffix: label(e.labelSuffix), missingBudget: missing)
        }

        // Not known yet: the same placeholder the app shows before its first scan.
        guard let spend = r.spend else {
            if isGraphic { return make(outline: true) }
            return e.type == .dot ? make(color: .neutral) : make(text: pendingText)
        }
        // A fixed color never depends on a budget.
        let fixedColor: ResolvedColor? = {
            switch e.color {
            case .fixedAuto: return .menuBar
            case .fixedHex(let hex): return .fixed(hex)
            case .standard: return nil
            }
        }()
        func curve() -> ResolvedColor {
            fixedColor ?? r.pace.map { .curve(Budget.color(ratio: Budget.ratio(spend: spend, budget: $0))) } ?? .menuBar
        }

        // The element needs a budget and none is set.
        if e.needsBudget, r.budgetSource == nil {
            switch e.type.traits.noBudget {
            case .spendInMenuBarColor: return make(text: Format.dollars(spend, centsBelow: cents), color: fixedColor ?? .menuBar)
            case .placeholder: return make(text: ElementTraits.placeholderText)
            case .emptyOutline: return make(outline: true)
            case .neutralDot: return make(color: .neutral)
            }
        }

        let budget = r.budget ?? 0
        switch e.type {
        case .usageText:
            return make(text: Format.dollars(spend, centsBelow: cents), color: curve())
        case .budgetText:
            return make(text: Format.dollars(budget, centsBelow: cents), color: curve())
        case .percentText:
            let percent = Budget.ratio(spend: spend, budget: budget) * 100
            return make(text: "\(percent.isFinite ? min(Int(percent.rounded()), maxPercent) : maxPercent)%", color: curve())
        case .remainingText:
            return make(text: Format.dollars(budget - spend, centsBelow: cents), color: curve())
        case .pie, .ring, .barHorizontal, .barVertical:
            let fill = min(max(Budget.ratio(spend: spend, budget: budget), 0), 1)
            var today = 0.0
            if e.marker == .today, budget > 0, Budget.isTodayNotable(today: r.todaySpend ?? 0, month: spend) {
                today = min((r.todaySpend ?? 0) / budget, 1)
            }
            return make(fill: fill, today: today, color: curve())
        case .dot:
            return make(color: curve())
        }
    }

    private static func label(_ label: ElementLabel) -> ResolvedLabel {
        ResolvedLabel(text: label.text, usesElementColor: label.color == .element)
    }
}
