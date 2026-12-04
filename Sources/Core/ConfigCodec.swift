import Foundation

/// One problem or warning found while reading a configuration, with the JSON path it is about (`/` is the whole
/// document, `/menuBar/elements/1/scope` one property). Two issues with the same text at different paths stay two.
struct ImportIssue: Equatable {
    let path: String
    let message: String
}

/// The outcome of reading a configuration, as a plan to apply later. It carries the `Config` it was computed from
/// (`base`), so whoever applies it can tell that the store changed in between and recompute.
struct ImportResult: Equatable {
    /// The configuration the plan was computed against (absent groups are unchanged relative to it).
    let base: Config
    /// The new configuration; `nil` exactly when there are problems.
    let config: Config?
    let problems: [ImportIssue]
    let warnings: [ImportIssue]

    var isAccepted: Bool { config != nil }
}

/// Writes and reads the configuration file: the one format behind storage, export, import and the clipboard.
enum ConfigCodec {
    // MARK: Emitting

    /// The configuration as JSON text: two-space indentation, the requirements' key order, every applicable field
    /// explicit, `null` for an unset budget, `weekStart` as stored (never resolved). No trailing newline.
    static func emit(_ config: Config) -> String {
        let settings = config.settings
        let budgets = settings.budgets
        var lines = [
            "{",
            "  \"version\": \(Config.currentVersion),",
            "  \"settings\": {",
            "    \"budget\": { \"monthly\": \(budget(budgets.monthly)), \"weekly\": \(budget(budgets.weekly)), \"daily\": \(budget(budgets.daily)) },",
            "    \"weekStart\": \(string(settings.weekStart.rawValue)),",
            "    \"refreshSeconds\": \(number(settings.refreshSeconds))",
            "  },",
            "  \"menuBar\": {",
        ]
        let elements = config.menuBar.elements
        if elements.isEmpty {
            lines.append("    \"elements\": []")
        } else {
            lines.append("    \"elements\": [")
            for (index, element) in elements.enumerated() {
                lines.append("      {")
                lines.append(contentsOf: emitFields(of: element).map { "        " + $0 })
                lines.append(index == elements.count - 1 ? "      }" : "      },")
            }
            lines.append("    ]")
        }
        lines.append("  }")
        lines.append("}")
        return lines.joined(separator: "\n")
    }

    /// The element's lines (without indentation). Whether a property is written depends only on whether the element
    /// holds it, and an `Element` holds exactly what its type's traits say applies.
    private static func emitFields(of element: Element) -> [String] {
        var fields = [
            "\"type\": \(string(element.type.rawValue)), \"scope\": \(string(element.scope.rawValue))",
            "\"color\": \(color(element.color))",
        ]
        if let cents = element.centsBelow { fields.append("\"centsBelow\": \(centsValue(cents))") }
        fields.append("\"labelPrefix\": \(label(element.labelPrefix))")
        fields.append("\"labelSuffix\": \(label(element.labelSuffix))")
        if let marker = element.marker { fields.append("\"marker\": \(string(marker.rawValue))") }
        return fields.enumerated().map { $0.offset == fields.count - 1 ? $0.element : $0.element + "," }
    }

    private static func color(_ color: ElementColor) -> String {
        switch color {
        case .standard: return "{ \"mode\": \"standard\" }"
        case .fixedAuto: return "{ \"mode\": \"fixed\", \"value\": \"auto\" }"
        case .fixedHex(let hex): return "{ \"mode\": \"fixed\", \"value\": \(string(hex.text)) }"
        }
    }

    private static func label(_ label: ElementLabel) -> String {
        "{ \"text\": \(string(label.text)), \"color\": \(string(label.color.rawValue)) }"
    }

    private static func centsValue(_ cents: CentsSetting) -> String {
        switch cents.canonical {
        case .never: return "0"
        case .below(let amount): return number(amount)
        case .always: return "\"always\""
        }
    }

    private static func budget(_ amount: Double?) -> String { amount.map(number) ?? "null" }

    /// A JSON string literal. `JSONSerialization` does the escaping; `.withoutEscapingSlashes` keeps `/` readable.
    private static func string(_ text: String) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: text, options: [.fragmentsAllowed, .withoutEscapingSlashes])) ?? Data("\"\"".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    /// A JSON number for a finite value: integers without a fraction, everything else as the shortest text that reads
    /// back as the same `Double` (a `JSONSerialization` fragment would print `0.1` as `0.10000000000000001`).
    static func number(_ value: Double) -> String {
        if value == value.rounded(), abs(value) < 1e15 { return String(Int64(value)) }
        return "\(value)"
    }

    // MARK: Importing

    /// Reads configuration text against the configuration it would replace.
    static func parse(_ text: String, current: Config) -> ImportResult {
        parse(Data(text.utf8), current: current)
    }

    /// Reads configuration bytes against the configuration it would replace. Pure: it applies nothing. It looks at the
    /// raw `JSONSerialization` values before converting any of them, and collects every problem, each with its path.
    static func parse(_ data: Data, current: Config) -> ImportResult {
        var reader = Reader()
        let config = reader.readDocument(data, current: current)
        let accepted = reader.problems.isEmpty ? config : nil
        return ImportResult(base: current, config: accepted, problems: reader.problems, warnings: reader.warnings)
    }

    private struct Reader {
        var problems: [ImportIssue] = []
        var warnings: [ImportIssue] = []

        // MARK: Raw values

        private mutating func problem(_ path: String, _ message: String) { problems.append(ImportIssue(path: path, message: message)) }
        private mutating func warn(_ path: String, _ message: String) { warnings.append(ImportIssue(path: path, message: message)) }

        private static func isBoolean(_ number: NSNumber) -> Bool { CFGetTypeID(number) == CFBooleanGetTypeID() }

        /// What a raw value is, for messages.
        private static func describe(_ value: Any) -> String {
            if value is NSNull { return "null" }
            if let number = value as? NSNumber { return isBoolean(number) ? (number.boolValue ? "true" : "false") : "a number" }
            if value is String { return "a string" }
            if value is [Any] { return "an array" }
            if value is [String: Any] { return "an object" }
            return "something else"
        }

        private static func child(_ path: String, _ key: String) -> String {
            path + "/" + key.replacingOccurrences(of: "~", with: "~0").replacingOccurrences(of: "/", with: "~1")
        }

        private mutating func asObject(_ value: Any, _ path: String) -> [String: Any]? {
            if let object = value as? [String: Any] { return object }
            problem(path, "expected an object, found \(Self.describe(value))")
            return nil
        }

        /// A finite number. A boolean is not one, although `JSONSerialization` hands both back as `NSNumber`.
        private mutating func asNumber(_ value: Any, _ path: String) -> Double? {
            guard let number = value as? NSNumber, !Self.isBoolean(number) else {
                problem(path, "expected a number, found \(Self.describe(value))")
                return nil
            }
            let double = number.doubleValue
            guard double.isFinite else {
                problem(path, "the number is out of range")
                return nil
            }
            return double
        }

        private mutating func asString(_ value: Any, _ path: String) -> String? {
            if let text = value as? String { return text }
            problem(path, "expected a string, found \(Self.describe(value))")
            return nil
        }

        private mutating func warnUnknownKeys(_ object: [String: Any], known: [String], _ path: String) {
            for key in object.keys.sorted() where !known.contains(key) {
                warn(Self.child(path, key), "unknown key, ignored")
            }
        }

        private static func choices(_ values: [String]) -> String { values.map { "\"\($0)\"" }.joined(separator: ", ") }

        // MARK: Document

        mutating func readDocument(_ data: Data, current: Config) -> Config? {
            let root: Any
            do {
                root = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
            } catch {
                let detail = (error as NSError).userInfo[NSDebugDescriptionErrorKey] as? String ?? error.localizedDescription
                problem("/", "not valid JSON: \(detail)")
                return nil
            }
            guard let document = asObject(root, "/") else { return nil }
            warnUnknownKeys(document, known: ["version", "settings", "menuBar"], "")

            if let raw = document["version"], let version = asNumber(raw, "/version"), version != Double(Config.currentVersion) {
                problem("/version", "unsupported version \(ConfigCodec.number(version)); this app reads version \(Config.currentVersion)")
                return nil  // another version's other fields cannot be judged by this version's rules
            }

            var settings = current.settings
            if let raw = document["settings"], let read = readSettings(raw, current: current.settings) { settings = read }
            var menuBar = current.menuBar
            if let raw = document["menuBar"], let read = readMenuBar(raw) { menuBar = read }
            return Config(settings: settings, menuBar: menuBar)
        }

        // MARK: Settings

        private mutating func readSettings(_ raw: Any, current: PortableSettings) -> PortableSettings? {
            guard let object = asObject(raw, "/settings") else { return nil }
            warnUnknownKeys(object, known: ["budget", "weekStart", "refreshSeconds"], "/settings")

            var budgets = current.budgets
            if let rawBudget = object["budget"], let budget = asObject(rawBudget, "/settings/budget") {
                warnUnknownKeys(budget, known: ["monthly", "weekly", "daily"], "/settings/budget")
                // null clears a budget; an absent key leaves it unchanged.
                if let edit = readBudget(budget["monthly"], "/settings/budget/monthly") { budgets.monthly = edit.amount }
                if let edit = readBudget(budget["weekly"], "/settings/budget/weekly") { budgets.weekly = edit.amount }
                if let edit = readBudget(budget["daily"], "/settings/budget/daily") { budgets.daily = edit.amount }
            }

            var weekStart = WeekStart.locale
            if let rawWeekStart = object["weekStart"], let text = asString(rawWeekStart, "/settings/weekStart") {
                if let known = WeekStart(rawValue: text) { weekStart = known } else {
                    problem("/settings/weekStart", "unknown week start \"\(text)\"; expected one of \(Self.choices(WeekStart.allCases.map { $0.rawValue }))")
                }
            }

            var refreshSeconds = PortableSettings.defaultRefreshSeconds
            if let rawRefresh = object["refreshSeconds"], let seconds = asNumber(rawRefresh, "/settings/refreshSeconds") {
                if PortableSettings.isValidRefreshSeconds(seconds) { refreshSeconds = seconds } else {
                    problem("/settings/refreshSeconds", "must be at least \(ConfigCodec.number(PortableSettings.minRefreshSeconds)) seconds")
                }
            }
            return PortableSettings(budgets: budgets, weekStart: weekStart, refreshSeconds: refreshSeconds)
        }

        /// `nil`: the key is absent or has a problem (leave the budget as it is). Otherwise the new amount, itself `nil` for `null`.
        private mutating func readBudget(_ raw: Any?, _ path: String) -> BudgetEdit? {
            guard let raw else { return nil }
            if raw is NSNull { return BudgetEdit(amount: nil) }
            guard let amount = asNumber(raw, path) else { return nil }
            guard Settings.isValidLimit(amount) else {
                let range = Settings.limitRange
                problem(path, "must be between \(ConfigCodec.number(range.lowerBound)) and \(ConfigCodec.number(range.upperBound)), or null")
                return nil
            }
            return BudgetEdit(amount: amount)
        }

        private struct BudgetEdit { let amount: Double? }

        // MARK: Menu bar

        private mutating func readMenuBar(_ raw: Any) -> MenuBar? {
            guard let object = asObject(raw, "/menuBar") else { return nil }
            warnUnknownKeys(object, known: ["elements"], "/menuBar")
            guard let rawElements = object["elements"] else { return Config.default.menuBar }  // omitted: the documented default
            guard let list = rawElements as? [Any] else {
                problem("/menuBar/elements", "expected an array, found \(Self.describe(rawElements))")
                return nil
            }
            if list.count > MenuBar.maxElements {
                problem("/menuBar/elements", "at most \(MenuBar.maxElements) elements are allowed, found \(list.count)")
            }
            var elements: [Element] = []
            for (index, item) in list.enumerated() {
                if let element = readElement(item, "/menuBar/elements/\(index)") { elements.append(element) }
            }
            return MenuBar(elements: elements)
        }

        // MARK: Elements

        private mutating func readElement(_ raw: Any, _ path: String) -> Element? {
            guard let object = asObject(raw, path) else { return nil }
            warnUnknownKeys(object, known: ["type", "scope"] + ElementProperty.allCases.map { $0.rawValue }, path)

            let type = readEnum(ElementType.self, object["type"], Self.child(path, "type"), what: "type")
            let scope = readEnum(Scope.self, object["scope"], Self.child(path, "scope"), what: "scope")

            let color = object["color"].map { readColor($0, Self.child(path, "color")) } ?? ElementColor.standard
            let prefix = object["labelPrefix"].map { readLabel($0, Self.child(path, "labelPrefix")) } ?? ElementLabel.empty
            let suffix = object["labelSuffix"].map { readLabel($0, Self.child(path, "labelSuffix")) } ?? ElementLabel.empty

            var cents: CentsSetting?
            if let rawCents = object["centsBelow"] {
                let key = Self.child(path, "centsBelow")
                if applies(.centsBelow, type, scope) == false { warnDropped(key, type, scope) } else { cents = readCents(rawCents, key) }
            }
            var marker: Marker?
            if let rawMarker = object["marker"] {
                let key = Self.child(path, "marker")
                if applies(.marker, type, scope) == false { warnDropped(key, type, scope) } else { marker = readMarker(rawMarker, key) }
            }

            guard let type, let scope else { return nil }
            return Element(type: type, scope: scope, color: color, labelPrefix: prefix, labelSuffix: suffix, centsBelow: cents, marker: marker)
        }

        /// Whether the property applies; `nil` when the type or scope that decides it is missing or invalid.
        private func applies(_ property: ElementProperty, _ type: ElementType?, _ scope: Scope?) -> Bool? {
            guard let type else { return nil }
            if let scope { return type.applies(property, scope: scope) }
            // Without a scope, it is settled only if the scope cannot matter.
            let anyScope = Scope.allCases.map { type.applies(property, scope: $0) }
            return Set(anyScope).count == 1 ? anyScope[0] : nil
        }

        private mutating func warnDropped(_ path: String, _ type: ElementType?, _ scope: Scope?) {
            let kind = type.map { "a \($0.rawValue) element" } ?? "this element"
            let withScope = scope.map { " with scope \($0.rawValue)" } ?? ""
            warn(path, "does not apply to \(kind)\(withScope) and was dropped")
        }

        private mutating func readEnum<E: RawRepresentable & CaseIterable>(_ type: E.Type, _ raw: Any?, _ path: String, what: String) -> E?
        where E.RawValue == String {
            guard let raw else {
                problem(path, "required")
                return nil
            }
            guard let text = asString(raw, path) else { return nil }
            if let value = E(rawValue: text) { return value }
            problem(path, "unknown \(what) \"\(text)\"; expected one of \(Self.choices(E.allCases.map { $0.rawValue }))")
            return nil
        }

        private mutating func readCents(_ raw: Any, _ path: String) -> CentsSetting? {
            if let text = raw as? String {
                if text == "always" { return .always }
                problem(path, "expected a number of dollars (0 for never) or \"always\", found \"\(text)\"")
                return nil
            }
            guard let amount = asNumber(raw, path) else { return nil }
            guard amount >= 0 else {
                problem(path, "must be 0 (never), a positive dollar amount or \"always\"")
                return nil
            }
            return amount == 0 ? CentsSetting.never : CentsSetting.below(amount)
        }

        private mutating func readMarker(_ raw: Any, _ path: String) -> Marker? {
            guard let text = asString(raw, path) else { return nil }
            if let marker = Marker(rawValue: text) { return marker }
            problem(path, "unknown marker \"\(text)\"; expected one of \(Self.choices(Marker.allCases.map { $0.rawValue }))")
            return nil
        }

        private mutating func readColor(_ raw: Any, _ path: String) -> ElementColor {
            guard let object = asObject(raw, path) else { return .standard }
            warnUnknownKeys(object, known: ["mode", "value"], path)
            let modePath = Self.child(path, "mode"), valuePath = Self.child(path, "value")
            guard let rawMode = object["mode"] else {
                problem(modePath, "required")
                return .standard
            }
            guard let mode = asString(rawMode, modePath) else { return .standard }
            switch mode {
            case "standard":
                if object["value"] != nil { warn(valuePath, "does not apply to mode \"standard\" and was dropped") }
                return .standard
            case "fixed":
                guard let rawValue = object["value"] else {
                    problem(valuePath, "required for mode \"fixed\"")
                    return .standard
                }
                guard let value = asString(rawValue, valuePath) else { return .standard }
                if value == "auto" { return .fixedAuto }
                if let hex = HexColor(value) { return .fixedHex(hex) }
                problem(valuePath, "must be \"auto\" or a color like \"#a1b2c3\" (six hex digits, no alpha), found \"\(value)\"")
                return .standard
            default:
                problem(modePath, "unknown mode \"\(mode)\"; expected \"standard\" or \"fixed\"")
                return .standard
            }
        }

        private mutating func readLabel(_ raw: Any, _ path: String) -> ElementLabel {
            guard let object = asObject(raw, path) else { return .empty }
            warnUnknownKeys(object, known: ["text", "color"], path)
            var label = ElementLabel.empty
            if let rawText = object["text"], let text = asString(rawText, Self.child(path, "text")) { label.text = text }
            if let rawColor = object["color"], let text = asString(rawColor, Self.child(path, "color")) {
                if let color = LabelColor(rawValue: text) { label.color = color } else {
                    problem(Self.child(path, "color"), "unknown label color \"\(text)\"; expected one of \(Self.choices(LabelColor.allCases.map { $0.rawValue }))")
                }
            }
            return label
        }
    }
}
