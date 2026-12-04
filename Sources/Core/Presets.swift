import Foundation

/// A ready-made set of menu bar elements. Applying one replaces the elements and leaves every other setting alone.
struct Preset {
    let name: String
    let summary: String
    let menuBar: MenuBar

    func applied(to config: Config) -> Config {
        var result = config
        result.menuBar = menuBar
        return result
    }

    /// The budget field to focus after applying this preset, or nil when the budgets already cover every element.
    func fieldToFocus(budgets: Budgets) -> Scope? {
        menuBar.elements.compactMap { budgets.fieldToFix($0) }.first
    }

    private static func make(_ name: String, _ summary: String, _ elements: [Element]) -> Preset {
        var menuBar = MenuBar()
        for element in elements { menuBar.add(element) }
        return Preset(name: name, summary: summary, menuBar: menuBar)
    }

    /// What every preset's text amounts use: cents only below $10, so a larger amount reads as whole dollars.
    static let centsBelow = CentsSetting.below(10)

    static let all: [Preset] = [
        make("Classic", "A pie for the month and today's spend",
             [Element(type: .pie, scope: .month), Element(type: .usageText, scope: .day, centsBelow: centsBelow)]),
        make("Daily", "Today's spend, colored against today's budget",
             [Element(type: .usageText, scope: .day, centsBelow: centsBelow)]),
        make("Weekly", "A bar and the amount for the week",
             [Element(type: .barHorizontal, scope: .week), Element(type: .usageText, scope: .week, centsBelow: centsBelow)]),
        make("Left today", "What is left of today's budget",
             [Element(type: .remainingText, scope: .day, labelSuffix: ElementLabel(text: " left", color: .menuBarColor), centsBelow: centsBelow)]),
    ]
}
