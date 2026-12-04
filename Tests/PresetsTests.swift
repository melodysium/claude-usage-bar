import Foundation

func testPresets() {
    func preset(_ name: String) -> Preset { Preset.all.first { $0.name == name }! }
    check(Preset.all.map(\.name) == ["Classic", "Daily", "Weekly", "Left today"], "the four presets from the requirements, in order")
    check(Set(Preset.all.map(\.name)).count == Preset.all.count, "preset names are distinct")

    check(preset("Classic").menuBar.elements.map { [$0.type, $0.scope].map(String.init(describing:)).joined(separator: " ") } == ["pie month", "usageText day"]
          && preset("Daily").menuBar.elements.count == 1
          && preset("Weekly").menuBar.elements.map(\.type) == [.barHorizontal, .usageText]
          && preset("Left today").menuBar.elements.first?.labelSuffix.text == " left", "each preset has the elements the requirements list")
    check(Preset.all.allSatisfy { $0.menuBar.elements.allSatisfy { $0.color == .standard } }, "presets use the standard color")
    // Every text amount in a preset shows cents only below $10 (a graphic has no cents setting at all).
    let amounts = Preset.all.flatMap { $0.menuBar.elements }.filter { $0.centsBelow != nil }
    check(amounts.count == 4 && amounts.allSatisfy { $0.centsBelow == .below(10) }, "every text element in a preset shows cents below $10")
    check(Preset.all.flatMap { $0.menuBar.elements }.filter { $0.centsBelow == nil }.allSatisfy { !$0.type.applies(.centsBelow, scope: $0.scope) },
          "only graphics lack a cents setting in the presets")

    // Applying one replaces the elements and nothing else.
    var config = Config.default
    config.settings.budgets = Budgets(monthly: 300, weekly: nil, daily: 10)
    config.settings.weekStart = .monday
    config.settings.refreshSeconds = 300
    let applied = preset("Weekly").applied(to: config)
    check(applied.menuBar == preset("Weekly").menuBar && applied.settings == config.settings, "applying a preset keeps budgets, week start and refresh")
    check(applied != config && config.menuBar == Config.default.menuBar, "the original config is untouched")

    // Which budget field to focus.
    let nothing = Budgets()
    check(preset("Classic").fieldToFocus(budgets: nothing) == .month, "Classic needs the monthly budget first")
    check(preset("Weekly").fieldToFocus(budgets: nothing) == .week && preset("Left today").fieldToFocus(budgets: nothing) == .day
          && preset("Daily").fieldToFocus(budgets: nothing) == .day, "the others need their own scope's field")
    check(preset("Classic").fieldToFocus(budgets: Budgets(monthly: 300)) == nil, "no field to focus when the budget it needs is set")
    check(preset("Daily").fieldToFocus(budgets: Budgets(monthly: 300)) == nil && preset("Daily").fieldToFocus(budgets: Budgets(weekly: 70)) == nil
          && preset("Left today").fieldToFocus(budgets: Budgets(weekly: 70)) == nil, "a higher scope's budget covers a day")
    check(preset("Weekly").fieldToFocus(budgets: Budgets(monthly: 300)) == nil && preset("Weekly").fieldToFocus(budgets: Budgets(daily: 10)) == .week,
          "a monthly budget covers a week, a daily one does not")
    check(preset("Classic").fieldToFocus(budgets: Budgets(weekly: 70, daily: 10)) == .month, "a lower scope's budget does not cover the month")

    // The warning row and the presets share one rule.
    let usage = Element(type: .usageText, scope: .day)
    check(Budgets().fieldToFix(usage) == .day && Budgets(daily: 5).fieldToFix(usage) == nil && Budgets().fieldToFix(Element(type: .usageText, scope: .day, color: .fixedAuto)) == nil,
          "an element is missing a budget only if it needs one and none resolves")
}
