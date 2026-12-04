import Foundation

/// The period an element measures.
enum Scope: String, CaseIterable {
    case day, week, month
}

/// What an element draws. Raw values are the kebab-case names used in the configuration file.
enum ElementType: String, CaseIterable {
    case usageText = "usage-text"
    case budgetText = "budget-text"
    case percentText = "percent-text"
    case remainingText = "remaining-text"
    case pie
    case ring
    case barHorizontal = "bar-horizontal"
    case barVertical = "bar-vertical"
    case dot
}

/// The optional properties of an `Element`. Raw values are the keys in the configuration file.
enum ElementProperty: String, CaseIterable {
    case color, labelPrefix, labelSuffix, centsBelow, marker
}

enum BudgetNeed: Equatable {
    /// The element cannot render without a budget for its scope.
    case always
    /// Only the `standard` color (spend against pace) needs a budget; a fixed color does not.
    case onlyForStandardColor
}

/// What an element shows when it needs a budget and none resolves for its scope.
enum NoBudgetRendering: Equatable {
    /// The spend, in the menu bar's own color.
    case spendInMenuBarColor
    /// `ElementTraits.placeholderText`.
    case placeholder
    case emptyOutline
    case neutralDot
}

/// Everything that differs between element types, in one place. The codec, the editor rows, the warning rows and the
/// renderer read these and never re-encode the rules.
struct ElementTraits: Equatable {
    static let placeholderText = "?"

    /// Whether `centsBelow` applies.
    let cents: Bool
    /// The scopes for which `marker` applies (empty: never).
    let markerScopes: Set<Scope>
    let budget: BudgetNeed
    let noBudget: NoBudgetRendering

    func needsBudget(color: ElementColor) -> Bool {
        switch budget {
        case .always: return true
        case .onlyForStandardColor: return color == .standard
        }
    }
}

extension ElementType {
    /// The single place that says which optional properties apply to a type, and how it renders without a budget.
    /// No `default:`, so adding a type is a compile error until it is described here.
    var traits: ElementTraits {
        switch self {
        case .usageText:
            return ElementTraits(cents: true, markerScopes: [], budget: .onlyForStandardColor, noBudget: .spendInMenuBarColor)
        case .budgetText:
            return ElementTraits(cents: true, markerScopes: [], budget: .always, noBudget: .placeholder)
        case .percentText:
            return ElementTraits(cents: false, markerScopes: [], budget: .always, noBudget: .placeholder)
        case .remainingText:
            return ElementTraits(cents: true, markerScopes: [], budget: .always, noBudget: .placeholder)
        case .pie, .ring, .barHorizontal, .barVertical:
            return ElementTraits(cents: false, markerScopes: [.week, .month], budget: .always, noBudget: .emptyOutline)
        case .dot:
            return ElementTraits(cents: false, markerScopes: [], budget: .onlyForStandardColor, noBudget: .neutralDot)
        }
    }

    /// Whether `property` applies to an element of this type and `scope`.
    func applies(_ property: ElementProperty, scope: Scope) -> Bool {
        switch property {
        case .color, .labelPrefix, .labelSuffix: return true
        case .centsBelow: return traits.cents
        case .marker: return traits.markerScopes.contains(scope)
        }
    }

    /// The properties that apply, in `ElementProperty.allCases` order.
    func applicableProperties(scope: Scope) -> [ElementProperty] {
        ElementProperty.allCases.filter { applies($0, scope: scope) }
    }
}
