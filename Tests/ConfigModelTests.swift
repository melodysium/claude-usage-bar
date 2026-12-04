import Foundation

/// A small deterministic generator (SplitMix64), so the random sequences below are the same on every run.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// An element with every optional property set to something other than its default, whatever applies.
func fullyLoaded(_ type: ElementType, _ scope: Scope) -> Element {
    Element(type: type, scope: scope, color: .fixedHex(HexColor("#a1b2c3")!),
            labelPrefix: ElementLabel(text: " p ", color: .element), labelSuffix: ElementLabel(text: " s ", color: .element),
            centsBelow: .below(5), marker: .today)
}

func testConfigModel() {
    // MARK: traits: the table in the requirements, written out independently of the code under test
    struct Expected { let cents: Bool; let marker: Bool; let budget: BudgetNeed; let rendering: NoBudgetRendering }
    let table: [ElementType: Expected] = [
        .usageText: Expected(cents: true, marker: false, budget: .onlyForStandardColor, rendering: .spendInMenuBarColor),
        .budgetText: Expected(cents: true, marker: false, budget: .always, rendering: .placeholder),
        .percentText: Expected(cents: false, marker: false, budget: .always, rendering: .placeholder),
        .remainingText: Expected(cents: true, marker: false, budget: .always, rendering: .placeholder),
        .pie: Expected(cents: false, marker: true, budget: .always, rendering: .emptyOutline),
        .ring: Expected(cents: false, marker: true, budget: .always, rendering: .emptyOutline),
        .barHorizontal: Expected(cents: false, marker: true, budget: .always, rendering: .emptyOutline),
        .barVertical: Expected(cents: false, marker: true, budget: .always, rendering: .emptyOutline),
        .dot: Expected(cents: false, marker: false, budget: .onlyForStandardColor, rendering: .neutralDot),
    ]
    check(table.count == ElementType.allCases.count, "the traits table in the checks lists every element type")
    check(ElementType.allCases.map { $0.rawValue } == ["usage-text", "budget-text", "percent-text", "remaining-text", "pie", "ring",
                                                       "bar-horizontal", "bar-vertical", "dot"], "element types have kebab-case raw values")
    check(Scope.allCases.map { $0.rawValue } == ["day", "week", "month"], "scopes are day, week, month")
    for type in ElementType.allCases {
        let expected = table[type]!
        let traits = type.traits
        check(traits.cents == expected.cents, "traits: cents for \(type.rawValue)")
        check(traits.budget == expected.budget && traits.noBudget == expected.rendering, "traits: budget need and no-budget rendering for \(type.rawValue)")
        for scope in Scope.allCases {
            let markerApplies = expected.marker && scope != .day
            check(type.applies(.marker, scope: scope) == markerApplies, "traits: marker for \(type.rawValue) \(scope.rawValue)")
            check(type.applies(.centsBelow, scope: scope) == expected.cents, "traits: centsBelow for \(type.rawValue) \(scope.rawValue)")
            check(type.applies(.color, scope: scope) && type.applies(.labelPrefix, scope: scope) && type.applies(.labelSuffix, scope: scope),
                  "traits: color and labels apply to \(type.rawValue) \(scope.rawValue)")
        }
    }
    check(ElementType.usageText.traits.needsBudget(color: .standard) && !ElementType.usageText.traits.needsBudget(color: .fixedAuto),
          "usage-text needs a budget only for the standard color")
    check(ElementType.dot.traits.needsBudget(color: .standard) && !ElementType.dot.traits.needsBudget(color: .fixedHex(HexColor("#000000")!)),
          "dot needs a budget only for the standard color")
    check(ElementType.pie.traits.needsBudget(color: .fixedAuto) && ElementType.budgetText.traits.needsBudget(color: .fixedAuto),
          "pie and budget-text need a budget whatever the color")

    // MARK: elements never hold an inapplicable property
    var everyCombinationNormalized = true
    for type in ElementType.allCases {
        for scope in Scope.allCases {
            let element = fullyLoaded(type, scope)
            let centsOK = (element.centsBelow != nil) == type.applies(.centsBelow, scope: scope)
            let markerOK = (element.marker != nil) == type.applies(.marker, scope: scope)
            if !(centsOK && markerOK) { everyCombinationNormalized = false; check(false, "element \(type.rawValue) \(scope.rawValue) holds exactly the applicable properties") }
            if element.applies(.centsBelow), element.centsBelow != .below(5) { everyCombinationNormalized = false }
            if element.applies(.marker), element.marker != .today { everyCombinationNormalized = false }
        }
    }
    check(everyCombinationNormalized, "all 27 type and scope combinations hold exactly the applicable properties, with their values kept")

    let bare = Element(type: .usageText, scope: .day)
    check(bare.color == .standard && bare.labelPrefix == .empty && bare.labelSuffix == .empty && bare.centsBelow == .below(100) && bare.marker == nil,
          "an element built with defaults has standard color, empty labels and cents below 100")
    check(Element(type: .pie, scope: .month).marker == .off && Element(type: .pie, scope: .day).marker == nil,
          "an applicable marker defaults to none and an inapplicable one is absent")

    var element = fullyLoaded(.usageText, .month)
    element.type = .percentText
    check(element.centsBelow == nil, "changing the type drops a property that stops applying")
    element.type = .usageText
    check(element.centsBelow == .below(100), "changing the type back restores the default, not the dropped value")
    element.centsBelow = .always
    element.type = .budgetText
    check(element.centsBelow == .always, "changing between types that both have cents keeps the value")
    var pie = fullyLoaded(.pie, .week)
    pie.scope = .day
    check(pie.marker == nil, "changing the scope drops the marker")
    pie.scope = .month
    check(pie.marker == .off, "changing the scope back restores the default marker")
    pie.marker = .today
    pie.type = .dot
    check(pie.marker == nil && pie.centsBelow == nil, "changing a pie to a dot drops the marker")
    var percent = Element(type: .percentText, scope: .day)
    percent.centsBelow = .always
    percent.marker = .today
    check(percent.centsBelow == nil && percent.marker == nil, "assigning an inapplicable property does not store it")
    var usage = Element(type: .usageText, scope: .day)
    usage.centsBelow = nil
    check(usage.centsBelow == .below(100), "assigning nil to an applicable property restores its default")
    check(fullyLoaded(.pie, .week).labelPrefix.text == " p " && fullyLoaded(.pie, .week).labelSuffix.text == " s ",
          "labels are kept exactly as given, with their spaces")

    // MARK: cents settings and colors
    check(CentsSetting.below(0).canonical == .never && CentsSetting.below(.infinity).canonical == .always, "cents 0 is never and infinity is always")
    check(CentsSetting.below(.nan).canonical == .default && CentsSetting.below(-1).canonical == .default, "a NaN or negative cents threshold becomes the default")
    check(CentsSetting.never.threshold == 0 && CentsSetting.always.threshold == .infinity && CentsSetting.below(12.5).threshold == 12.5,
          "cents settings map to the Format.dollars threshold")
    check(Element(type: .usageText, scope: .day, centsBelow: .below(0)).centsBelow == .never, "an element stores a zero threshold as never")
    check(HexColor("#A1B2C3")?.text == "#a1b2c3", "hex colors are stored in lowercase")
    check(HexColor("#abc") == nil && HexColor("#a1b2c3ff") == nil && HexColor("a1b2c3") == nil && HexColor("#a1b2cg") == nil && HexColor("#a1b2c３") == nil,
          "hex colors reject the short form, alpha, a missing hash and non-hex digits")
    check(HexColor("#0a80ff").map { [$0.red, $0.green, $0.blue] } == [10, 128, 255], "hex colors expose their channels")

    // MARK: the six-element limit
    var full = MenuBar()
    for _ in 0..<MenuBar.maxElements { full.add(Element(type: .dot, scope: .day)) }
    check(MenuBar.maxElements == 6 && full.elements.count == 6 && !full.canAdd, "a menu bar holds six elements and then cannot add")
    check(full.add(Element(type: .pie, scope: .day)) == false && full.elements.count == 6, "adding a seventh element is refused and changes nothing")
    check(full.duplicate(at: 0) == false && full.elements.count == 6, "duplicating on a full menu bar is refused and changes nothing")
    check(MenuBar(elements: Array(repeating: Element(type: .dot, scope: .day), count: 7)) == nil
          && MenuBar(elements: Array(repeating: Element(type: .dot, scope: .day), count: 6))?.elements.count == 6,
          "building a menu bar from seven elements fails and from six succeeds")
    check(MenuBar().elements.isEmpty && MenuBar().canAdd, "a menu bar can be empty")

    var generator = SeededGenerator(seed: 20_261_204)
    var randomBar = MenuBar()
    var neverOverSix = true, sawFull = false, sawEmpty = false, expectedCount = 0
    let types = ElementType.allCases, scopes = Scope.allCases
    for _ in 0..<5000 {
        let index = Int.random(in: -1..<8, using: &generator)
        let before = randomBar.elements.count
        switch Int.random(in: 0..<5, using: &generator) {
        case 0: randomBar.add(Element(type: types.randomElement(using: &generator)!, scope: scopes.randomElement(using: &generator)!))
        case 1: randomBar.remove(at: index)
        case 2: randomBar.move(from: index, to: Int.random(in: -1..<8, using: &generator))
        case 3: randomBar.duplicate(at: index)
        default: randomBar.update(at: index) { $0.type = types.randomElement(using: &generator)! }
        }
        expectedCount = randomBar.elements.count
        if expectedCount > MenuBar.maxElements || abs(expectedCount - before) > 1 { neverOverSix = false }
        if expectedCount == 6 { sawFull = true }
        if expectedCount == 0 { sawEmpty = true }
    }
    check(neverOverSix, "random add, remove, move, duplicate and update sequences never exceed six elements")
    check(sawFull && sawEmpty, "the random sequences reach both a full and an empty menu bar")

    var order = MenuBar()
    for scope in Scope.allCases { order.add(Element(type: .usageText, scope: scope)) }
    check(order.move(from: 0, to: 2) && order.elements.map { $0.scope } == [.week, .month, .day], "move puts the element at the target index")
    check(order.move(from: 2, to: 0) && order.elements.map { $0.scope } == [.day, .week, .month], "move back restores the order")
    check(!order.move(from: 0, to: 3) && !order.move(from: -1, to: 0) && order.elements.count == 3, "moves out of range are refused")
    check(order.duplicate(at: 1) && order.elements.map { $0.scope } == [.day, .week, .week, .month] && order.elements[1] == order.elements[2],
          "duplicate inserts an equal copy after the original")
    check(order.remove(at: 2) && !order.remove(at: 9) && order.elements.map { $0.scope } == [.day, .week, .month], "remove drops one element and ignores a bad index")
    check(order.update(at: 0) { $0.type = .pie; $0.scope = .month; $0.marker = .today } && order.elements[0].marker == .today
          && order.update(at: 0) { $0.type = .dot } && order.elements[0].marker == nil && !order.update(at: 7) { _ in },
          "update goes through normalization and ignores a bad index")

    // MARK: budgets and portable settings
    var budgets = Budgets(monthly: 100, weekly: 0, daily: .nan)
    check(budgets.monthly == 100 && budgets.weekly == nil && budgets.daily == nil, "building budgets leaves invalid amounts unset")
    budgets.weekly = 25
    budgets.weekly = -3
    budgets.monthly = .infinity
    budgets.daily = 2_000_000_000
    check(budgets.weekly == 25 && budgets.monthly == 100 && budgets.daily == nil, "assigning an invalid budget is ignored")
    budgets.weekly = nil
    check(budgets.weekly == nil, "a budget can be cleared")
    check(budgets.amount(for: .month) == 100 && budgets.amount(for: .week) == nil && budgets.amount(for: .day) == nil, "amount(for:) reads the scope's own budget")
    check(PortableSettings(refreshSeconds: 9.9).refreshSeconds == 60 && PortableSettings(refreshSeconds: .infinity).refreshSeconds == 60
          && PortableSettings(refreshSeconds: 10).refreshSeconds == 10, "refresh below 10 seconds or not finite falls back to 60")
    var portable = PortableSettings()
    portable.refreshSeconds = 5
    check(portable.refreshSeconds == 60, "assigning an invalid refresh interval is ignored")
    check(WeekStart.allCases.map { $0.rawValue } == ["locale", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"],
          "week starts are locale and the weekdays")
    check(WeekStart.locale.weekday == nil && WeekStart.sunday.weekday == 1 && WeekStart.monday.weekday == 2 && WeekStart.saturday.weekday == 7,
          "week starts map to Calendar weekday numbers")

    // MARK: default and reset
    let standard = Config.default
    check(Config.currentVersion == 1, "the config version is 1")
    check(standard.menuBar.elements.count == 2 && standard.menuBar.elements.map { $0.scope } == [.day, .month]
          && standard.menuBar.elements.allSatisfy { $0.type == .usageText && $0.color == .fixedAuto && $0.centsBelow == .below(100) && $0.labelPrefix == .empty }
          && standard.menuBar.elements.map { $0.labelSuffix.text } == ["d", "m"], "the default config is a day and a month usage-text, suffixed d and m")
    check(standard.settings == PortableSettings() && standard.settings.budgets == Budgets() && standard.settings.weekStart == .locale
          && standard.settings.refreshSeconds == 60, "the default settings have no budgets, the locale week start and a 60 second refresh")

    var customized = standard
    customized.settings.budgets = Budgets(monthly: 200, weekly: 60, daily: 9)
    customized.settings.weekStart = .friday
    customized.settings.refreshSeconds = 300
    customized.menuBar = MenuBar()
    customized.menuBar.add(fullyLoaded(.ring, .week))
    var expectedReset = standard
    expectedReset.settings.budgets = Budgets(monthly: 200, weekly: 60, daily: 9)
    check(Config.reset(keepingBudgetsOf: customized) == expectedReset, "reset keeps the budgets and resets everything else")
    check(Config.reset(keepingBudgetsOf: standard) == standard, "resetting the default config changes nothing")
}
