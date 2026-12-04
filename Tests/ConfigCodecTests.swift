import Foundation

/// The default configuration exactly as it is exported (and as the requirements show it), without a trailing newline.
let defaultConfigJSON = """
{
  "version": 1,
  "settings": {
    "budget": { "monthly": null, "weekly": null, "daily": null },
    "weekStart": "locale",
    "refreshSeconds": 60
  },
  "menuBar": {
    "elements": [
      {
        "type": "usage-text", "scope": "day",
        "color": { "mode": "fixed", "value": "auto" },
        "centsBelow": 100,
        "labelPrefix": { "text": "", "color": "none" },
        "labelSuffix": { "text": "d", "color": "none" }
      },
      {
        "type": "usage-text", "scope": "month",
        "color": { "mode": "fixed", "value": "auto" },
        "centsBelow": 100,
        "labelPrefix": { "text": "", "color": "none" },
        "labelSuffix": { "text": "m", "color": "none" }
      }
    ]
  }
}
"""

/// Every type and scope at least once, spread over configs of at most six elements, with every color mode, cents
/// setting, marker and label kind, and settings that vary from config to config.
func codecSampleConfigs() -> [Config] {
    var combos: [(ElementType, Scope)] = []
    for type in ElementType.allCases { for scope in Scope.allCases { combos.append((type, scope)) } }
    let colors: [ElementColor] = [.standard, .fixedAuto, .fixedHex(HexColor("#0a80ff")!)]
    let cents: [CentsSetting] = [.never, .below(12.5), .always, .below(0.1), .below(100)]
    let markers: [Marker] = [.today, .off]
    let labels = [ElementLabel(text: " lead ", color: .element), ElementLabel(text: "a/b \"q\" \\ é 🙂\t  x", color: .menuBarColor), ElementLabel.empty]
    let weeks = WeekStart.allCases
    let refreshes: [TimeInterval] = [30, 60, 300, 10.5, 1e9]
    let budgets = [Budgets(monthly: 123.45, weekly: 0.1, daily: 1e9), Budgets(monthly: 1.0 / 3), Budgets(), Budgets(weekly: 0.01, daily: 12.5)]
    var configs: [Config] = []
    for start in stride(from: 0, to: combos.count, by: MenuBar.maxElements) {
        var menuBar = MenuBar()
        for (offset, combo) in combos[start..<min(start + MenuBar.maxElements, combos.count)].enumerated() {
            let i = start + offset
            menuBar.add(Element(type: combo.0, scope: combo.1, color: colors[i % 3], labelPrefix: labels[i % 3], labelSuffix: labels[(i + 1) % 3],
                                centsBelow: cents[i % 5], marker: markers[i % 2]))
        }
        let j = configs.count
        configs.append(Config(settings: PortableSettings(budgets: budgets[j % budgets.count], weekStart: weeks[j % weeks.count],
                                                         refreshSeconds: refreshes[j % refreshes.count]), menuBar: menuBar))
    }
    configs.append(Config(settings: PortableSettings(weekStart: .sunday), menuBar: MenuBar()))
    return configs
}

func codecJSONObject(_ text: String) -> [String: Any] {
    (try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]) ?? [:]
}

/// The keys the emitter writes for one element.
func codecEmittedKeys(of element: Element) -> Set<String> {
    var config = Config.default
    config.menuBar = MenuBar()
    config.menuBar.add(element)
    let menuBar = codecJSONObject(ConfigCodec.emit(config))["menuBar"] as? [String: Any]
    let elements = menuBar?["elements"] as? [[String: Any]] ?? []
    return Set(elements.first?.keys.map { $0 } ?? [])
}

/// A document with one element built from the given JSON object body.
func codecDocument(elements: [String]) -> String { "{\"menuBar\":{\"elements\":[\(elements.joined(separator: ","))]}}" }
func codecElement(_ extra: String = "") -> String { "{\"type\":\"usage-text\",\"scope\":\"day\"\(extra)}" }
func codecSettings(_ body: String) -> String { "{\"settings\":{\(body)}}" }

func testConfigCodec() {
    // MARK: emitting
    check(ConfigCodec.emit(.default) == defaultConfigJSON, "the default config is emitted byte for byte as in the requirements")
    check(!ConfigCodec.emit(.default).contains("\t") && !ConfigCodec.emit(.default).hasSuffix("\n"), "emitted JSON uses spaces and has no trailing newline")
    check(ConfigCodec.emit(.default).contains("\"weekStart\": \"locale\""), "weekStart is exported as locale, never resolved to a weekday")
    check([0.1, 60, 12.5, 1.0 / 3, 1e9, 1e21, 1e-7, 123456789.123].map { ConfigCodec.number($0) }
          == ["0.1", "60", "12.5", "0.3333333333333333", "1000000000", "1e+21", "1e-07", "123456789.123"], "numbers are written as the shortest text that reads back the same")
    var odd = Config.default
    odd.menuBar = MenuBar()
    odd.menuBar.add(Element(type: .usageText, scope: .day, labelPrefix: ElementLabel(text: "a/b \"q\" \\ é\n", color: .element)))
    let oddText = ConfigCodec.emit(odd)
    check(oddText.contains("\"a/b \\\"q\\\" \\\\ é\\n\""), "label text is escaped by JSONSerialization, with slashes and non-ASCII left alone")
    check(ConfigCodec.emit(Config(settings: PortableSettings(), menuBar: MenuBar())).contains("\"elements\": []"), "an empty menu bar is exported as an empty list")

    // MARK: round trips
    let defaultRead = ConfigCodec.parse(defaultConfigJSON, current: Config.reset(keepingBudgetsOf: .default))
    check(defaultRead.config == .default && defaultRead.problems.isEmpty && defaultRead.warnings.isEmpty, "parsing the exported default gives the default back, with nothing to report")
    var roundTripped = true, textStable = true
    for config in codecSampleConfigs() {
        let text = ConfigCodec.emit(config)
        let read = ConfigCodec.parse(text, current: .default)
        if read.config != config || !read.problems.isEmpty || !read.warnings.isEmpty { roundTripped = false }
        if let again = read.config, ConfigCodec.emit(again) != text { textStable = false }
    }
    check(roundTripped, "parse(emit(config)) equals the config for every type, scope, color mode, cents setting, marker and label")
    check(textStable, "emit(parse(emit(config))) equals emit(config)")
    check(codecSampleConfigs().flatMap { $0.menuBar.elements.map { $0.type } }.reduce(into: Set<ElementType>()) { $0.insert($1) } == Set(ElementType.allCases),
          "the round trip samples cover every element type")
    check(Set(codecSampleConfigs().flatMap { $0.menuBar.elements.map { "\($0.type)/\($0.scope)" } }).count == 27, "the round trip samples cover every type and scope combination")
    var twins = Config.default
    twins.menuBar = MenuBar()
    twins.menuBar.add(fullyLoaded(.pie, .week))
    twins.menuBar.add(fullyLoaded(.pie, .week))
    check(ConfigCodec.parse(ConfigCodec.emit(twins), current: .default).config?.menuBar.elements.count == 2, "two identical elements round-trip as two")
    var lowerCase = Config.default
    lowerCase.menuBar = MenuBar()
    lowerCase.menuBar.add(Element(type: .dot, scope: .day, color: .fixedHex(HexColor("#A1B2C3")!)))
    check(ConfigCodec.emit(lowerCase).contains("\"#a1b2c3\""), "hex colors are exported in lowercase")

    // MARK: inapplicable properties are never stored or exported
    for type in ElementType.allCases {
        for scope in Scope.allCases {
            let applicable = Set(["type", "scope"] + type.applicableProperties(scope: scope).map { $0.rawValue })
            check(codecEmittedKeys(of: fullyLoaded(type, scope)) == applicable, "emitted keys equal the applicable properties for \(type.rawValue) \(scope.rawValue)")
            let everything = "{\"type\":\"\(type.rawValue)\",\"scope\":\"\(scope.rawValue)\",\"color\":{\"mode\":\"standard\"},\"centsBelow\":5,\"marker\":\"today\","
                + "\"labelPrefix\":{\"text\":\"p\",\"color\":\"none\"},\"labelSuffix\":{\"text\":\"s\",\"color\":\"none\"}}"
            let read = ConfigCodec.parse(codecDocument(elements: [everything]), current: .default)
            let dropped = ElementProperty.allCases.filter { [.centsBelow, .marker].contains($0) && !type.applies($0, scope: scope) }
            check(read.problems.isEmpty && read.warnings.map { $0.path } == dropped.sorted { $0.rawValue < $1.rawValue }.map { "/menuBar/elements/0/\($0.rawValue)" }
                  && read.config.map { codecEmittedKeys(of: $0.menuBar.elements[0]) } == applicable,
                  "importing every property drops and warns about exactly the inapplicable ones for \(type.rawValue) \(scope.rawValue)")
        }
    }

    // MARK: the element limit in JSON
    let valid = codecElement()
    check(ConfigCodec.parse(codecDocument(elements: Array(repeating: valid, count: 6)), current: .default).config?.menuBar.elements.count == 6,
          "a six-element document is accepted")
    let seven = ConfigCodec.parse(codecDocument(elements: Array(repeating: valid, count: 7)), current: .default)
    check(seven.config == nil && seven.problems.map { $0.path } == ["/menuBar/elements"], "a seven-element document is one problem")
    check(ConfigCodec.parse(codecDocument(elements: []), current: .default).config?.menuBar.elements.isEmpty == true, "an empty element list is accepted")

    // MARK: distinct occurrences stay distinct
    let twice = ConfigCodec.parse(codecDocument(elements: [codecElement().replacingOccurrences(of: "\"day\"", with: "\"year\""),
                                                           codecElement().replacingOccurrences(of: "\"day\"", with: "\"year\"")]), current: .default)
    check(twice.problems.map { $0.path } == ["/menuBar/elements/0/scope", "/menuBar/elements/1/scope"] && twice.problems[0].message == twice.problems[1].message,
          "the same bad value in two elements gives two problems at two paths, with equal text")
    let faults = """
    {"settings":{"budget":{"monthly":true,"weekly":0,"daily":"5"},"weekStart":"Monday","refreshSeconds":9},
     "menuBar":{"elements":[
       {"type":"pi","scope":"day"},
       {"type":"usage-text","scope":"year","centsBelow":"Always"},
       {"type":"usage-text","scope":"day","color":{"mode":"fixed","value":"#abc"},"labelSuffix":{"text":5}},
       {"type":"pie","scope":"week","marker":"yes","labelPrefix":{"color":"red"},"color":{"mode":"gradient"}},
       "not an object",
       {"scope":"day"},
       {"type":"dot","scope":"day"}]}}
    """
    let many = ConfigCodec.parse(faults, current: .default)
    let expectedPaths = ["/settings/budget/monthly", "/settings/budget/weekly", "/settings/budget/daily", "/settings/weekStart", "/settings/refreshSeconds",
                         "/menuBar/elements", "/menuBar/elements/0/type", "/menuBar/elements/1/scope", "/menuBar/elements/1/centsBelow",
                         "/menuBar/elements/2/color/value", "/menuBar/elements/2/labelSuffix/text", "/menuBar/elements/3/color/mode",
                         "/menuBar/elements/3/marker", "/menuBar/elements/3/labelPrefix/color", "/menuBar/elements/4", "/menuBar/elements/5/type"]
    check(many.config == nil && many.problems.map { $0.path }.sorted() == expectedPaths.sorted(),
          "a document with sixteen independent faults gives sixteen problems at sixteen distinct paths")
    check(Set(many.problems.map { $0.path }).count == many.problems.count, "problem paths are all different")

    // MARK: raw values are checked before they are converted
    check(ConfigCodec.parse(codecSettings("\"refreshSeconds\":true"), current: .default).problems.map { $0.path } == ["/settings/refreshSeconds"],
          "true is not a number of seconds")
    check(ConfigCodec.parse(codecSettings("\"budget\":{\"monthly\":true}"), current: .default).problems.map { $0.path } == ["/settings/budget/monthly"],
          "true is not a budget")
    check(ConfigCodec.parse(codecSettings("\"budget\":{\"daily\":false}"), current: .default).problems.map { $0.path } == ["/settings/budget/daily"],
          "false is not a budget either, although it reads as 0")
    check(ConfigCodec.parse(codecDocument(elements: [codecElement(",\"centsBelow\":true")]), current: .default).problems.map { $0.path } == ["/menuBar/elements/0/centsBelow"],
          "true is not a cents threshold")
    check(ConfigCodec.parse("{\"version\":true}", current: .default).problems.map { $0.path } == ["/version"], "true is not version 1")
    check(ConfigCodec.parse("{\"version\":\"1\"}", current: .default).problems.map { $0.path } == ["/version"], "the string 1 is not version 1")
    check(ConfigCodec.parse("{\"version\":1.0}", current: .default).config != nil && ConfigCodec.parse("{}", current: .default).config != nil, "version 1.0 and a missing version are read as 1")
    check(ConfigCodec.parse(codecSettings("\"budget\":{\"monthly\":1e999}"), current: .default).config == nil
          && ConfigCodec.parse(codecSettings("\"budget\":{\"monthly\":1e999}"), current: .default).problems.count == 1, "1e999 is a problem")
    check(ConfigCodec.parse(codecSettings("\"budget\":{\"monthly\":-1e999}"), current: .default).problems.map { $0.path } == ["/settings/budget/monthly"],
          "-1e999 is out of range at its own path")
    check(ConfigCodec.parse(codecSettings("\"refreshSeconds\":1e308"), current: .default).config?.settings.refreshSeconds == 1e308, "a huge but finite refresh interval is accepted")
    check(ConfigCodec.parse(codecSettings("\"budget\":{\"monthly\":-0}"), current: .default).problems.map { $0.path } == ["/settings/budget/monthly"],
          "a budget of -0 is not a budget")
    check(ConfigCodec.parse(codecSettings("\"budget\":{\"monthly\":0}"), current: .default).problems.map { $0.path } == ["/settings/budget/monthly"],
          "a budget of 0 is not a budget (it is below the minimum)")
    check(ConfigCodec.parse(codecSettings("\"budget\":{\"monthly\":0.01,\"weekly\":1000000000}"), current: .default).config?.settings.budgets == Budgets(monthly: 0.01, weekly: 1e9),
          "budgets at both ends of the allowed range are accepted")
    check(ConfigCodec.parse(codecSettings("\"budget\":{\"monthly\":1000000000.01}"), current: .default).problems.count == 1
          && ConfigCodec.parse(codecSettings("\"budget\":{\"monthly\":0.0099}"), current: .default).problems.count == 1, "budgets just outside the allowed range are problems")
    check(ConfigCodec.parse(codecSettings("\"refreshSeconds\":10"), current: .default).config?.settings.refreshSeconds == 10
          && ConfigCodec.parse(codecSettings("\"refreshSeconds\":9.99"), current: .default).problems.map { $0.path } == ["/settings/refreshSeconds"], "refresh must be at least 10 seconds")
    check(ConfigCodec.parse(codecSettings("\"refreshSeconds\":null"), current: .default).problems.map { $0.path } == ["/settings/refreshSeconds"], "a null refresh interval is a problem")

    func cents(_ json: String) -> ImportResult { ConfigCodec.parse(codecDocument(elements: [codecElement(",\"centsBelow\":\(json)")]), current: .default) }
    check(cents("\"always\"").config?.menuBar.elements[0].centsBelow == .always, "centsBelow \"always\" is accepted")
    check(cents("\"Always\"").problems.map { $0.path } == ["/menuBar/elements/0/centsBelow"] && cents("\"ALWAYS\"").config == nil, "centsBelow in the wrong case is a problem")
    check(cents("0").config?.menuBar.elements[0].centsBelow == .never && cents("-0").config?.menuBar.elements[0].centsBelow == .never, "centsBelow 0 and -0 are never")
    check(cents("12.5").config?.menuBar.elements[0].centsBelow == .below(12.5), "centsBelow takes a dollar amount")
    check(cents("-1").problems.count == 1 && cents("null").problems.count == 1 && cents("\"5\"").problems.count == 1 && cents("-1e999").problems.count == 1,
          "centsBelow rejects negatives, null, numeric strings and out-of-range numbers")

    // Labels keep their whitespace and unicode; colors keep their case rules.
    let spaced = ConfigCodec.parse(codecDocument(elements: [codecElement(",\"labelPrefix\":{\"text\":\"  a  b \",\"color\":\"element\"},\"labelSuffix\":{\"text\":\" é🙂 \"}")]), current: .default)
    check(spaced.config?.menuBar.elements[0].labelPrefix == ElementLabel(text: "  a  b ", color: .element)
          && spaced.config?.menuBar.elements[0].labelSuffix == ElementLabel(text: " é🙂 ", color: .menuBarColor), "labels keep leading, trailing and inner spaces and unicode, and default their color")
    func color(_ json: String) -> ImportResult { ConfigCodec.parse(codecDocument(elements: [codecElement(",\"color\":\(json)")]), current: .default) }
    check(color("{\"mode\":\"fixed\",\"value\":\"#A1B2C3\"}").config?.menuBar.elements[0].color == .fixedHex(HexColor("#a1b2c3")!)
          && ConfigCodec.emit(color("{\"mode\":\"fixed\",\"value\":\"#A1B2C3\"}").config!).contains("\"#a1b2c3\""), "#A1B2C3 is stored and exported as #a1b2c3")
    check(color("{\"mode\":\"fixed\",\"value\":\"#abc\"}").problems.count == 1 && color("{\"mode\":\"fixed\",\"value\":\"#a1b2c3ff\"}").problems.count == 1
          && color("{\"mode\":\"fixed\",\"value\":\"a1b2c3\"}").problems.count == 1 && color("{\"mode\":\"fixed\",\"value\":\"AUTO\"}").problems.count == 1, "short, alpha, hash-less and wrong-case colors are problems")
    check(color("{\"mode\":\"fixed\"}").problems.map { $0.path } == ["/menuBar/elements/0/color/value"] && color("{\"value\":\"auto\"}").problems.map { $0.path } == ["/menuBar/elements/0/color/mode"],
          "a fixed color needs its value and every color needs its mode")
    check(color("{\"mode\":\"standard\"}").config?.menuBar.elements[0].color == .standard && color("{\"mode\":\"fixed\",\"value\":\"auto\"}").config?.menuBar.elements[0].color == .fixedAuto,
          "standard and fixed auto colors are accepted")
    check(color("{\"mode\":\"standard\",\"value\":\"auto\"}").warnings.map { $0.path } == ["/menuBar/elements/0/color/value"] && color("{\"mode\":\"standard\",\"value\":\"auto\"}").config != nil,
          "a value on a standard color is dropped with a warning")
    check(color("\"red\"").problems.map { $0.path } == ["/menuBar/elements/0/color"], "a color must be an object")

    // MARK: structure: absent groups, null versus absent, defaults
    var customized = Config.default
    customized.settings = PortableSettings(budgets: Budgets(monthly: 100, weekly: 20, daily: 5), weekStart: .friday, refreshSeconds: 300)
    customized.menuBar = MenuBar()
    customized.menuBar.add(fullyLoaded(.ring, .month))
    let empty = ConfigCodec.parse("{}", current: customized)
    check(empty.config == customized && empty.base == customized && empty.warnings.isEmpty, "an empty document leaves every group unchanged and records what it was computed from")
    let onlyMenu = ConfigCodec.parse(codecDocument(elements: [codecElement()]), current: customized)
    check(onlyMenu.config?.settings == customized.settings && onlyMenu.config?.menuBar.elements.count == 1 && onlyMenu.config?.menuBar.elements[0].type == .usageText,
          "a present menuBar replaces the list and an absent settings group is unchanged")
    let onlySettings = ConfigCodec.parse(codecSettings("\"weekStart\":\"monday\""), current: customized)
    check(onlySettings.config?.menuBar == customized.menuBar && onlySettings.config?.settings.weekStart == .monday, "a present settings group leaves an absent menuBar unchanged")
    check(onlySettings.config?.settings.refreshSeconds == 60 && onlySettings.config?.settings.budgets == customized.settings.budgets,
          "inside a present settings group an omitted refreshSeconds takes its default and an omitted budget group is unchanged")
    check(ConfigCodec.parse(codecSettings("\"refreshSeconds\":120"), current: customized).config?.settings.weekStart == .locale,
          "inside a present settings group an omitted weekStart takes its default")
    let budgetEdit = ConfigCodec.parse(codecSettings("\"budget\":{\"weekly\":null,\"daily\":7.5}"), current: customized)
    check(budgetEdit.config?.settings.budgets == Budgets(monthly: 100, weekly: nil, daily: 7.5), "null clears a budget, a number sets it and an absent key leaves it")
    check(ConfigCodec.parse(codecSettings("\"budget\":null"), current: customized).problems.map { $0.path } == ["/settings/budget"], "a null budget group is a problem")
    check(ConfigCodec.parse("{\"menuBar\":{\"elements\":[]}}", current: customized).config?.menuBar.elements.isEmpty == true, "a present empty element list clears the menu bar")
    check(ConfigCodec.parse("{\"menuBar\":{}}", current: customized).config?.menuBar == Config.default.menuBar, "a present menuBar without elements takes the default elements")
    check(ConfigCodec.parse(codecDocument(elements: [codecElement()]), current: customized).config?.menuBar.elements[0].color == .standard
          && ConfigCodec.parse(codecDocument(elements: [codecElement()]), current: customized).config?.menuBar.elements[0].labelSuffix == .empty, "an element's omitted properties take their defaults")
    check(ConfigCodec.parse(codecSettings("\"weekStart\":\"Monday\""), current: .default).problems.count == 1
          && ConfigCodec.parse(codecSettings("\"weekStart\":\"locale\""), current: customized).config?.settings.weekStart == .locale, "weekStart is a lowercase weekday or locale")

    // MARK: unknown keys, versions, and malformed documents
    let unknown = ConfigCodec.parse("""
    {"extra":1,"settings":{"x":1,"budget":{"yearly":3}},"menuBar":{"y":1,"elements":[{"type":"dot","scope":"day","z":1,"a/b":1,"color":{"mode":"standard","q":1},"labelPrefix":{"w":1}}]}}
    """, current: .default)
    check(unknown.config != nil && unknown.problems.isEmpty, "unknown keys do not stop an import")
    check(unknown.warnings.map { $0.path }.sorted() == ["/extra", "/menuBar/elements/0/a~1b", "/menuBar/elements/0/color/q", "/menuBar/elements/0/labelPrefix/w", "/menuBar/elements/0/z",
                                                         "/menuBar/y", "/settings/budget/yearly", "/settings/x"], "every unknown key is a warning at its own path, with slashes escaped")
    let newer = ConfigCodec.parse("{\"version\":2,\"settings\":{\"budget\":{\"monthly\":true}}}", current: .default)
    check(newer.config == nil && newer.problems.map { $0.path } == ["/version"], "an unknown version is rejected without judging the rest by this version's rules")
    check(ConfigCodec.parse("{\"version\":0}", current: .default).problems.count == 1 && ConfigCodec.parse("{\"version\":1.5}", current: .default).problems.count == 1, "versions 0 and 1.5 are rejected")
    for garbage in ["", "garbage", "[1]", "\"x\"", "null", "{\"version\":1", "true"] {
        let read = ConfigCodec.parse(garbage, current: .default)
        check(read.config == nil && read.problems.map { $0.path } == ["/"], "text that is not a configuration object is one problem at the root: \(garbage.isEmpty ? "empty" : garbage)")
    }
    check(ConfigCodec.parse("{\"settings\":[],\"menuBar\":5}", current: .default).problems.map { $0.path } == ["/settings", "/menuBar"], "settings and menuBar must be objects")
    check(ConfigCodec.parse("{\"menuBar\":{\"elements\":{}}}", current: .default).problems.map { $0.path } == ["/menuBar/elements"], "elements must be an array")
    check(ConfigCodec.parse(codecDocument(elements: ["{}"]), current: .default).problems.map { $0.path } == ["/menuBar/elements/0/type", "/menuBar/elements/0/scope"],
          "type and scope are required, and both missing are two problems")
    check(ConfigCodec.parse(Data(ConfigCodec.emit(.default).utf8), current: .default).config == .default, "the same reader takes bytes as well as text")
    check(ConfigCodec.parse(codecDocument(elements: [codecElement(",\"centsBelow\":\"x\"")]), current: customized).base == customized, "a plan with problems still records what it was computed from")
}
